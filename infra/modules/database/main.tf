# Self-hosted MySQL 8.0: primary in db-a, replica in db-b (async GTID
# replication over TLS). Each server keeps its data on a separate encrypted
# EBS volume, so the VM can be replaced without losing the database.
# No RDS: the course requires a self-hosted engine (compared in the report).

locals {
  roles = {
    primary = { zone = "a", server_id = 1 }
    replica = { zone = "b", server_id = 2 }
  }
  # Fixed private IPs: the app and the replica always know where the DB is.
  ips = { for role, r in local.roles : role => cidrhost(var.subnets[r.zone].cidr, 10) }

  # MySQL host patterns ('10.86.10.%') for the app and db subnets
  app_hosts = join(" ", [for c in var.app_cidrs : "${join(".", slice(split(".", c), 0, 3))}.%"])
  db_hosts  = join(" ", [for z, s in var.subnets : "${join(".", slice(split(".", s.cidr), 0, 3))}.%"])
}

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

# Data disks first: their IDs go into the user data (the boot script finds
# the disk by its volume ID, not by a guessed /dev name).
resource "aws_ebs_volume" "data" {
  for_each = local.roles

  availability_zone = var.subnets[each.value.zone].az
  size              = var.data_volume_gb
  type              = "gp3"
  encrypted         = true

  tags = {
    Name   = "${var.prefix}-mysql-${each.key}-data"
    Role   = "mysql-${each.key}"
    Backup = "hourly"
  }
}

resource "aws_launch_template" "db" {
  for_each = local.roles

  name          = "${var.prefix}-mysql-${each.key}"
  image_id      = data.aws_ami.ubuntu.id
  instance_type = var.instance_type

  iam_instance_profile {
    name = var.instance_profile_name
  }


  metadata_options {
    http_tokens                 = "required" # IMDSv2 only
    http_put_response_hop_limit = 1
    http_endpoint               = "enabled"
  }

  credit_specification {
    cpu_credits = "standard" # no surprise charges for burst credits
  }

  block_device_mappings {
    device_name = "/dev/sda1"
    ebs {
      volume_size           = 8
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  user_data = base64encode(templatefile("${path.module}/user-data.sh.tftpl", {
    role                   = each.key
    server_id              = each.value.server_id
    region                 = var.region
    prefix                 = var.prefix
    primary_ip             = local.ips["primary"]
    bucket                 = var.bucket
    data_volume_id         = aws_ebs_volume.data[each.key].id
    retention_days         = var.backup_retention_days
    password_min_length    = var.password_min_length
    password_special_count = var.password_require_symbol ? 1 : 0
    app_hosts              = local.app_hosts
    db_hosts               = local.db_hosts
  }))

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name    = "${var.prefix}-mysql-${each.key}"
      Role    = "mysql-${each.key}"
      Project = var.prefix
    }
  }

  tag_specifications {
    resource_type = "volume"
    tags = {
      Name    = "${var.prefix}-mysql-${each.key}-root"
      Project = var.prefix
    }
  }

  lifecycle {
    # A newer Ubuntu AMI must not replace a database server by surprise.
    ignore_changes = [image_id]
  }
}

resource "aws_instance" "db" {
  for_each = local.roles

  subnet_id  = var.subnets[each.value.zone].id
  private_ip = local.ips[each.key]
  # SG is set here, not in the launch template: with subnet_id + private_ip the
  # API builds a network interface, and an LT-level SG list conflicts with it.
  vpc_security_group_ids = [var.security_group_id]

  # Same as the launch template, written here too so scanners (Trivy
  # AWS-0131) see that the root disk of this instance is encrypted.
  root_block_device {
    encrypted   = true
    volume_type = "gp3"
    volume_size = 8
  }

  launch_template {
    id      = aws_launch_template.db[each.key].id
    version = aws_launch_template.db[each.key].latest_version
  }

  tags = {
    Name = "${var.prefix}-mysql-${each.key}"
    Role = "mysql-${each.key}"
  }
}

resource "aws_volume_attachment" "data" {
  for_each = local.roles

  device_name = "/dev/sdf"
  volume_id   = aws_ebs_volume.data[each.key].id
  instance_id = aws_instance.db[each.key].id

  # Stop MySQL cleanly (instance stop) before the disk is detached on destroy
  stop_instance_before_detaching = true
}
