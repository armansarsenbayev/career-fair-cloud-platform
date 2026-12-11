# Internet-facing Application Load Balancer in both public subnets.
#   :80  -> redirect to :443
#   :443 -> target group = Traefik NodePort on every k3s node
# Health check: /readyz through the ingress, so a target is healthy only when
# Traefik, the app pod and its database/storage all answer.

variable "prefix" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "public_subnet_ids" {
  type = list(string)
}

variable "security_group_id" {
  type = string
}

variable "node_port" {
  type = number
}

variable "theme" {
  type = string
}

resource "aws_lb" "this" {
  name                       = substr("${var.prefix}-alb", 0, 32)
  load_balancer_type         = "application"
  internal                   = false
  subnets                    = var.public_subnet_ids
  security_groups            = [var.security_group_id]
  drop_invalid_header_fields = true
  idle_timeout               = 60

  tags = { Name = "${var.prefix}-alb" }
}

resource "aws_lb_target_group" "nodes" {
  name                 = substr("${var.prefix}-tg", 0, 32)
  port                 = var.node_port
  protocol             = "HTTP"
  vpc_id               = var.vpc_id
  target_type          = "instance"
  deregistration_delay = 30

  health_check {
    path                = "/readyz"
    port                = "traffic-port"
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  tags = { Name = "${var.prefix}-tg" }
}

# ---- TLS: self-signed certificate imported into ACM ----
# No domain in the lab, so the browser shows a warning; with a real domain
# this becomes an ACM-issued certificate validated by DNS (see ADR 0004).
resource "tls_private_key" "alb" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "alb" {
  private_key_pem       = tls_private_key.alb.private_key_pem
  validity_period_hours = 24 * 90
  allowed_uses          = ["key_encipherment", "digital_signature", "server_auth"]

  subject {
    common_name  = "career-fair-booths.local"
    organization = var.theme
  }

  dns_names = ["career-fair-booths.local", "*.elb.amazonaws.com", "*.us-east-1.elb.amazonaws.com"]
}

resource "aws_acm_certificate" "alb" {
  private_key      = tls_private_key.alb.private_key_pem
  certificate_body = tls_self_signed_cert.alb.cert_pem

  tags = { Name = "${var.prefix}-selfsigned" }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.this.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate.alb.arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.nodes.arn
  }
}

output "dns_name" {
  value = aws_lb.this.dns_name
}

output "arn_suffix" {
  value = aws_lb.this.arn_suffix
}

output "target_group_arn" {
  value = aws_lb_target_group.nodes.arn
}

output "target_group_arn_suffix" {
  value = aws_lb_target_group.nodes.arn_suffix
}
