# Security group chain, every hop by SG reference (not by CIDR):
#   internet --80/443--> alb --node_port--> nodes --3306--> db
# No 0.0.0.0/0 inbound anywhere except the ALB on 80/443. No SSH at all:
# shell access goes through SSM Session Manager.

resource "aws_security_group" "alb" {
  name        = "${var.prefix}-alb-sg"
  description = "ALB: HTTP/HTTPS from the internet"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.prefix}-alb-sg" }
}

resource "aws_security_group" "nodes" {
  name        = "${var.prefix}-nodes-sg"
  description = "Kubernetes nodes: ingress NodePort from the ALB, cluster traffic between nodes"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.prefix}-nodes-sg" }
}

resource "aws_security_group" "db" {
  name        = "${var.prefix}-db-sg"
  description = "MySQL: 3306 from the nodes and between primary and replica"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.prefix}-db-sg" }
}

# ---- ALB ----
resource "aws_vpc_security_group_ingress_rule" "alb_web" {
  for_each = { http = 80, https = 443 }

  security_group_id = aws_security_group.alb.id
  description       = "${upper(each.key)} from the internet"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = each.value
  to_port           = each.value
}

resource "aws_vpc_security_group_egress_rule" "alb_to_nodes" {
  security_group_id            = aws_security_group.alb.id
  description                  = "Only to the ingress NodePort on the nodes"
  referenced_security_group_id = aws_security_group.nodes.id
  ip_protocol                  = "tcp"
  from_port                    = var.node_port
  to_port                      = var.node_port
}

# ---- Nodes ----
resource "aws_vpc_security_group_ingress_rule" "nodes_from_alb" {
  security_group_id            = aws_security_group.nodes.id
  description                  = "Traefik NodePort from the ALB only"
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = var.node_port
  to_port                      = var.node_port
}

resource "aws_vpc_security_group_ingress_rule" "nodes_self" {
  security_group_id            = aws_security_group.nodes.id
  description                  = "k3s between nodes: API 6443, kubelet 10250, flannel VXLAN 8472/udp, metrics"
  referenced_security_group_id = aws_security_group.nodes.id
  ip_protocol                  = "-1"
}

resource "aws_vpc_security_group_egress_rule" "nodes_out" {
  security_group_id = aws_security_group.nodes.id
  description       = "Outbound via NAT: ECR, SSM, S3, CloudWatch, OS updates"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# ---- Database ----
resource "aws_vpc_security_group_ingress_rule" "db_from_nodes" {
  security_group_id            = aws_security_group.db.id
  description                  = "MySQL from the app tier only"
  referenced_security_group_id = aws_security_group.nodes.id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
}

resource "aws_vpc_security_group_ingress_rule" "db_replication" {
  security_group_id            = aws_security_group.db.id
  description                  = "MySQL replication between primary and replica"
  referenced_security_group_id = aws_security_group.db.id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
}

resource "aws_vpc_security_group_egress_rule" "db_out" {
  security_group_id = aws_security_group.db.id
  description       = "Outbound via NAT: OS updates, SSM, S3 backups, CloudWatch"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}
