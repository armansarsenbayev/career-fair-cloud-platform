# Monitoring and logging on CloudWatch:
#   * CloudWatch agent on every VM (installed and configured by SSM State
#     Manager, no change to the boot scripts): node memory/disk + log shipping
#     (pod JSON logs, MySQL error log, boot logs)
#   * MySQL metrics script on the DB servers: connections, replication lag
#   * 5 alarms -> SNS -> e-mail, a dashboard, saved Logs Insights queries
# App RED metrics, pods and HPA are in Prometheus + Grafana inside the cluster
# (deploy/k8s/70-*.yaml).

locals {
  logs = {
    app    = "/${var.prefix}/app"
    mysql  = "/${var.prefix}/mysql"
    system = "/${var.prefix}/system"
  }
}

# ---------------- alerts ----------------
resource "aws_sns_topic" "alerts" {
  name = "${var.prefix}-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  count = var.alert_email == "" ? 0 : 1

  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# ---------------- logs ----------------
resource "aws_cloudwatch_log_group" "this" {
  for_each = local.logs

  name              = each.value
  retention_in_days = var.log_retention_days
}

# ---------------- CloudWatch agent on all VMs ----------------
resource "aws_ssm_parameter" "cwagent_config" {
  name        = "/${var.prefix}/cloudwatch-agent/config"
  description = "CloudWatch agent config (not secret)"
  type        = "String"
  value = jsonencode({
    agent = { metrics_collection_interval = 60 }
    metrics = {
      namespace         = "Platform/Nodes"
      append_dimensions = { InstanceId = "$${aws:InstanceId}" }
      metrics_collected = {
        mem  = { measurement = ["mem_used_percent"] }
        disk = { measurement = ["used_percent"], resources = ["/", "/data"], drop_device = true }
      }
    }
    logs = {
      logs_collected = {
        files = {
          collect_list = [
            {
              # containerd log files of the app pods (one JSON line per request)
              file_path       = "/var/log/pods/career-fair_campus-app-*/app/*.log"
              log_group_name  = local.logs.app
              log_stream_name = "{instance_id}"
            },
            {
              file_path       = "/var/log/mysql/error.log"
              log_group_name  = local.logs.mysql
              log_stream_name = "{instance_id}"
            },
            {
              file_path       = "/var/log/user-data.log"
              log_group_name  = local.logs.system
              log_stream_name = "{instance_id}-boot"
            },
          ]
        }
      }
    }
  })
}

# Runs on every instance with Project=<prefix>, including ASG nodes that start later.
resource "aws_ssm_association" "cwagent" {
  name             = "AWS-RunShellScript"
  association_name = "${var.prefix}-cloudwatch-agent"

  targets {
    key    = "tag:Project"
    values = [var.prefix]
  }

  parameters = {
    commands = templatefile("${path.module}/files/cwagent-install.sh.tftpl", {
      config_param = aws_ssm_parameter.cwagent_config.name
    })
  }

  depends_on = [aws_cloudwatch_log_group.this]
}

# MySQL metrics every minute on both DB servers (connections, replication lag)
resource "aws_ssm_association" "mysql_metrics" {
  name             = "AWS-RunShellScript"
  association_name = "${var.prefix}-mysql-metrics"

  targets {
    key    = "tag:Role"
    values = ["mysql-primary", "mysql-replica"]
  }

  parameters = {
    commands = file("${path.module}/files/mysql-metrics-install.sh")
  }
}

# ---------------- alarms (variant thresholds) ----------------
resource "aws_cloudwatch_metric_alarm" "node_cpu" {
  alarm_name          = "${var.prefix}-node-cpu-above-${var.alert_cpu_pct}"
  alarm_description   = "Average CPU of the k3s agent group above ${var.alert_cpu_pct} % (variant alert_cpu_pct)"
  namespace           = "AWS/EC2"
  metric_name         = "CPUUtilization"
  dimensions          = { AutoScalingGroupName = var.asg_name }
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = var.alert_cpu_pct
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]
}

resource "aws_cloudwatch_metric_alarm" "http_5xx" {
  alarm_name          = "${var.prefix}-5xx-above-${var.alert_5xx_per_min}-per-min"
  alarm_description   = "5xx from the targets + the ALB itself above ${var.alert_5xx_per_min} per minute (variant alert_5xx_per_min)"
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = var.alert_5xx_per_min
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]

  metric_query {
    id          = "e1"
    expression  = "FILL(m1, 0) + FILL(m2, 0)"
    label       = "5xx per minute"
    return_data = true
  }

  metric_query {
    id = "m1"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_Target_5XX_Count"
      dimensions  = { LoadBalancer = var.alb_arn_suffix }
      stat        = "Sum"
      period      = 60
    }
  }

  metric_query {
    id = "m2"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_ELB_5XX_Count"
      dimensions  = { LoadBalancer = var.alb_arn_suffix }
      stat        = "Sum"
      period      = 60
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "unhealthy_targets" {
  alarm_name          = "${var.prefix}-unhealthy-targets"
  alarm_description   = "At least one node failed the /readyz health check for 2 minutes"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "UnHealthyHostCount"
  dimensions          = { LoadBalancer = var.alb_arn_suffix, TargetGroup = var.target_group_arn_suffix }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  comparison_operator = "GreaterThanThreshold"
  threshold           = 0
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]
}

resource "aws_cloudwatch_metric_alarm" "latency_p95" {
  alarm_name          = "${var.prefix}-p95-latency-above-${var.latency_p95_seconds}s"
  alarm_description   = "p95 target response time above ${var.latency_p95_seconds} s for 3 minutes"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "TargetResponseTime"
  dimensions          = { LoadBalancer = var.alb_arn_suffix }
  extended_statistic  = "p95"
  period              = 60
  evaluation_periods  = 3
  comparison_operator = "GreaterThanThreshold"
  threshold           = var.latency_p95_seconds
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]
}

resource "aws_cloudwatch_metric_alarm" "replica_lag" {
  alarm_name          = "${var.prefix}-mysql-replica-lag"
  alarm_description   = "Replica more than ${var.replica_lag_seconds} s behind (or replication broken: the script reports 999999)"
  namespace           = "Platform/MySQL"
  metric_name         = "ReplicaLagSeconds"
  dimensions          = { Role = "replica" }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 3
  comparison_operator = "GreaterThanThreshold"
  threshold           = var.replica_lag_seconds
  treat_missing_data  = "missing"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]
}

# ---------------- saved Logs Insights queries ----------------
resource "aws_cloudwatch_query_definition" "request_trace" {
  name            = "${var.prefix}/trace-one-request-id"
  log_group_names = [local.logs.app]
  query_string    = <<-EOT
    fields @timestamp, @logStream as node
    | parse @message '"request_id": "*"' as request_id
    | parse @message '"method": "*"' as method
    | parse @message '"path": "*"' as path
    | parse @message '"status": *,' as status
    | parse @message '"duration_ms": *}' as duration_ms
    | filter request_id = "PUT-THE-REQUEST-ID-HERE"
    | sort @timestamp asc
  EOT
}

resource "aws_cloudwatch_query_definition" "errors" {
  name            = "${var.prefix}/5xx-per-minute"
  log_group_names = [local.logs.app]
  query_string    = <<-EOT
    parse @message '"status": *,' as status
    | parse @message '"request_id": "*"' as request_id
    | filter status >= 500
    | stats count() as errors, earliest(request_id) as example_request_id by bin(1m)
  EOT
}

resource "aws_cloudwatch_query_definition" "mysql_errors" {
  name            = "${var.prefix}/mysql-errors"
  log_group_names = [local.logs.mysql]
  query_string    = <<-EOT
    fields @timestamp, @logStream as server, @message
    | filter @message like /ERROR|Warning/
    | sort @timestamp desc
    | limit 50
  EOT
}
