# 3-tier network across 2 zones, carved from the variant CIDR (10.86.0.0/16):
#   public 10.86.0.0/24, 10.86.1.0/24   ALB + NAT
#   app    10.86.10.0/24, 10.86.11.0/24 Kubernetes nodes (private)
#   db     10.86.20.0/24, 10.86.21.0/24 MySQL primary / replica (private)

locals {
  subnets = {
    "public-a" = { tier = "public", az = var.azs[0], netnum = 0 }
    "public-b" = { tier = "public", az = var.azs[1], netnum = 1 }
    "app-a"    = { tier = "app", az = var.azs[0], netnum = 10 }
    "app-b"    = { tier = "app", az = var.azs[1], netnum = 11 }
    "db-a"     = { tier = "db", az = var.azs[0], netnum = 20 }
    "db-b"     = { tier = "db", az = var.azs[1], netnum = 21 }
  }

  tier_subnets = {
    for tier in ["public", "app", "db"] :
    tier => [for name, s in local.subnets : name if s.tier == tier]
  }
}

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "${var.prefix}-vpc" }
}

# Lock down the default security group of the VPC: no rules at all.
resource "aws_default_security_group" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.prefix}-default-locked" }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.prefix}-igw" }
}

resource "aws_subnet" "this" {
  for_each = local.subnets

  vpc_id            = aws_vpc.this.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, each.value.netnum)
  availability_zone = each.value.az
  # Nothing gets a public IP automatically, not even in the public tier:
  # only the ALB and the NAT gateway (Elastic IP) face the internet.
  map_public_ip_on_launch = false

  tags = {
    Name = "${var.prefix}-${each.key}"
    Tier = each.value.tier
  }
}

# ---- NAT: one gateway in zone a for both zones (budget, see docs/adr/0001) ----
resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "${var.prefix}-nat-eip" }
}

resource "aws_nat_gateway" "this" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.this["public-a"].id
  tags          = { Name = "${var.prefix}-nat-a" }

  depends_on = [aws_internet_gateway.this]
}

# ---- Route tables ----
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = { Name = "${var.prefix}-rt-public" }
}

resource "aws_route_table" "private" {
  for_each = toset(["app", "db"])

  vpc_id = aws_vpc.this.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.this.id
  }

  tags = { Name = "${var.prefix}-rt-${each.key}" }
}

resource "aws_route_table_association" "this" {
  for_each = local.subnets

  subnet_id      = aws_subnet.this[each.key].id
  route_table_id = each.value.tier == "public" ? aws_route_table.public.id : aws_route_table.private[each.value.tier].id
}

# Free gateway endpoint: S3 traffic (backups, attachments, ECR layers) skips
# the NAT gateway, so it costs nothing per GB and never leaves AWS.
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${data.aws_region.current.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [for rt in aws_route_table.private : rt.id]

  tags = { Name = "${var.prefix}-s3-endpoint" }
}

data "aws_region" "current" {}

# ---- Second layer: stateless NACL on the db subnets ----
# Security groups are the first layer. The NACL repeats the rule at the subnet
# edge: MySQL only from the app tier and between the two db subnets.
resource "aws_network_acl" "db" {
  vpc_id     = aws_vpc.this.id
  subnet_ids = [for name in local.tier_subnets["db"] : aws_subnet.this[name].id]
  tags       = { Name = "${var.prefix}-nacl-db" }
}

locals {
  mysql_sources = [for name in concat(local.tier_subnets["app"], local.tier_subnets["db"]) : aws_subnet.this[name].cidr_block]
  db_cidrs      = [for name in local.tier_subnets["db"] : aws_subnet.this[name].cidr_block]
}

# Inbound 100..130: MySQL from app-a, app-b, db-a, db-b
resource "aws_network_acl_rule" "in_mysql" {
  count = length(local.mysql_sources)

  network_acl_id = aws_network_acl.db.id
  rule_number    = 100 + count.index * 10
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = local.mysql_sources[count.index]
  from_port      = 3306
  to_port        = 3306
}

# Inbound 190: MySQL from anywhere else is denied before the ephemeral range
resource "aws_network_acl_rule" "in_mysql_deny" {
  network_acl_id = aws_network_acl.db.id
  rule_number    = 190
  egress         = false
  protocol       = "tcp"
  rule_action    = "deny"
  cidr_block     = "0.0.0.0/0"
  from_port      = 3306
  to_port        = 3306
}

# Inbound 200: replies to connections the DB servers opened (apt, SSM, S3)
resource "aws_network_acl_rule" "in_ephemeral" {
  network_acl_id = aws_network_acl.db.id
  rule_number    = 200
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
  from_port      = 1024
  to_port        = 65535
}

# Outbound 100/110: HTTPS and HTTP (package updates, SSM, S3, CloudWatch)
resource "aws_network_acl_rule" "out_web" {
  for_each = { "100" = 443, "110" = 80 }

  network_acl_id = aws_network_acl.db.id
  rule_number    = tonumber(each.key)
  egress         = true
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
  from_port      = each.value
  to_port        = each.value
}

# Outbound 120/130: replica -> primary on 3306
resource "aws_network_acl_rule" "out_mysql" {
  count = length(local.db_cidrs)

  network_acl_id = aws_network_acl.db.id
  rule_number    = 120 + count.index * 10
  egress         = true
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = local.db_cidrs[count.index]
  from_port      = 3306
  to_port        = 3306
}

# Outbound 200: replies to the app tier and to the replica, inside the VPC only
resource "aws_network_acl_rule" "out_ephemeral" {
  network_acl_id = aws_network_acl.db.id
  rule_number    = 200
  egress         = true
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = var.vpc_cidr
  from_port      = 1024
  to_port        = 65535
}
