# k3s-on-autoscaled-vms (variant fallback, docs/adr/0002):
#   server: 1 VM in app-a (10.86.10.10) = Kubernetes control plane
#   agents: Auto Scaling Group across app-a and app-b, join at boot
# Every node is a target of the ALB on the Traefik NodePort.

locals {
  server_ip = cidrhost(var.subnets["a"].cidr, 10)
}

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

locals {
  common_vars = {
    region       = var.region
    prefix       = var.prefix
    server_ip    = local.server_ip
    k3s_channel  = var.k3s_channel
    bucket       = var.bucket
    ecr_repo     = var.ecr_repository_url
    ecr_registry = var.ecr_registry
    namespace    = var.app_namespace
  }
}

# ---------------- server ----------------
resource "aws_launch_template" "server" {
  name          = "${var.prefix}-k3s-server"
  image_id      = data.aws_ami.ubuntu.id
  instance_type = var.server_instance_type

  iam_instance_profile {
    name = var.instance_profile_name
  }

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2 # pods (one hop more) reach the instance role
    http_endpoint               = "enabled"
  }

  credit_specification {
    cpu_credits = "standard"
  }

  block_device_mappings {
    device_name = "/dev/sda1"
    ebs {
      volume_size           = 20
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  user_data = base64encode(templatefile("${path.module}/server.sh.tftpl", local.common_vars))

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name    = "${var.prefix}-k3s-server"
      Role    = "k3s-server"
      Project = var.prefix
    }
  }

  tag_specifications {
    resource_type = "volume"
    tags = {
      Name    = "${var.prefix}-k3s-server-root"
      Project = var.prefix
    }
  }

  lifecycle {
    ignore_changes = [image_id]
  }
}

resource "aws_instance" "server" {
  subnet_id              = var.subnets["a"].id
  private_ip             = local.server_ip
  vpc_security_group_ids = [var.security_group_id]

  # Same as the launch template, written here too so scanners (Trivy
  # AWS-0131) see that the root disk of this instance is encrypted.
  root_block_device {
    encrypted   = true
    volume_type = "gp3"
    volume_size = 20
  }

  launch_template {
    id      = aws_launch_template.server.id
    version = aws_launch_template.server.latest_version
  }

  tags = {
    Name = "${var.prefix}-k3s-server"
    Role = "k3s-server"
  }
}

resource "aws_lb_target_group_attachment" "server" {
  target_group_arn = var.target_group_arn
  target_id        = aws_instance.server.id
}

# ---------------- agents ----------------
resource "aws_launch_template" "agent" {
  name                   = "${var.prefix}-k3s-agent"
  image_id               = data.aws_ami.ubuntu.id
  instance_type          = var.agent_instance_type
  vpc_security_group_ids = [var.security_group_id] # fine here: the ASG sets no ENI

  iam_instance_profile {
    name = var.instance_profile_name
  }

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
    http_endpoint               = "enabled"
  }

  credit_specification {
    cpu_credits = "standard"
  }

  block_device_mappings {
    device_name = "/dev/sda1"
    ebs {
      volume_size           = 20
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  user_data = base64encode(templatefile("${path.module}/agent.sh.tftpl", local.common_vars))

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name    = "${var.prefix}-k3s-agent"
      Role    = "k3s-agent"
      Project = var.prefix
    }
  }

  tag_specifications {
    resource_type = "volume"
    tags = {
      Name    = "${var.prefix}-k3s-agent-root"
      Project = var.prefix
    }
  }

  lifecycle {
    ignore_changes = [image_id]
  }
}

resource "aws_autoscaling_group" "agents" {
  name                      = "${var.prefix}-k3s-agents"
  min_size                  = var.agents_min
  max_size                  = var.agents_max
  desired_capacity          = var.agents_min
  vpc_zone_identifier       = [for z in ["a", "b"] : var.subnets[z].id]
  target_group_arns         = [var.target_group_arn]
  health_check_type         = "EC2" # replace VMs that die; app health is Kubernetes' job
  health_check_grace_period = 300
  default_instance_warmup   = 180

  launch_template {
    id      = aws_launch_template.agent.id
    version = aws_launch_template.agent.latest_version
  }

  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 50
    }
  }

  tag {
    key                 = "Name"
    value               = "${var.prefix}-k3s-agent"
    propagate_at_launch = true
  }

  tag {
    key                 = "Project"
    value               = var.prefix
    propagate_at_launch = true
  }

  depends_on = [aws_instance.server]
}

# steady traffic: one target-tracking policy with a modest CPU target
resource "aws_autoscaling_policy" "cpu" {
  name                      = "${var.prefix}-agents-cpu-target"
  autoscaling_group_name    = aws_autoscaling_group.agents.name
  policy_type               = "TargetTrackingScaling"
  estimated_instance_warmup = 180

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = var.node_cpu_target
  }
}
