# One CloudWatch dashboard: load balancer, nodes, database, alarms, error logs.
# (App RED metrics, pods and HPA: Grafana in the cluster.)

locals {
  lb   = { LoadBalancer = var.alb_arn_suffix }
  lbtg = { LoadBalancer = var.alb_arn_suffix, TargetGroup = var.target_group_arn_suffix }

  widgets = [
    {
      type       = "text", x = 0, y = 0, width = 24, height = 2
      properties = { markdown = "## ${var.prefix}: Career fair booths platform\nALB -> k3s (Traefik) -> campus-app -> MySQL primary/replica. Alarms e-mail the on-call address. App RED, pods and HPA: Grafana (SSM port-forward to :30300)." }
    },
    {
      type = "metric", x = 0, y = 2, width = 8, height = 6
      properties = {
        title   = "ALB requests per minute", region = var.region, view = "timeSeries", stat = "Sum", period = 60
        metrics = [["AWS/ApplicationELB", "RequestCount", "LoadBalancer", var.alb_arn_suffix]]
      }
    },
    {
      type = "metric", x = 8, y = 2, width = 8, height = 6
      properties = {
        title = "5xx per minute (alarm > ${var.alert_5xx_per_min})", region = var.region, view = "timeSeries", stat = "Sum", period = 60
        metrics = [
          ["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "LoadBalancer", var.alb_arn_suffix, { id = "t5", visible = false }],
          ["AWS/ApplicationELB", "HTTPCode_ELB_5XX_Count", "LoadBalancer", var.alb_arn_suffix, { id = "e5", visible = false }],
          [{ expression = "FILL(t5, 0)", label = "from targets", id = "ft" }],
          [{ expression = "FILL(e5, 0)", label = "from the ALB", id = "fe" }],
        ]
        annotations = { horizontal = [{ label = "alarm", value = var.alert_5xx_per_min }] }
      }
    },
    {
      type = "metric", x = 16, y = 2, width = 8, height = 6
      properties = {
        title = "Target response time (s)", region = var.region, view = "timeSeries", period = 60
        metrics = [
          ["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", var.alb_arn_suffix, { stat = "p50", label = "p50" }],
          ["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", var.alb_arn_suffix, { stat = "p95", label = "p95" }],
        ]
        annotations = { horizontal = [{ label = "p95 alarm", value = var.latency_p95_seconds }] }
      }
    },
    {
      type = "metric", x = 0, y = 8, width = 8, height = 6
      properties = {
        title = "Healthy / unhealthy targets", region = var.region, view = "timeSeries", stat = "Maximum", period = 60
        metrics = [
          ["AWS/ApplicationELB", "HealthyHostCount", "LoadBalancer", var.alb_arn_suffix, "TargetGroup", var.target_group_arn_suffix],
          ["AWS/ApplicationELB", "UnHealthyHostCount", "LoadBalancer", var.alb_arn_suffix, "TargetGroup", var.target_group_arn_suffix],
        ]
      }
    },
    {
      type = "metric", x = 8, y = 8, width = 8, height = 6
      properties = {
        title = "CPU % (alarm > ${var.alert_cpu_pct} on the agent group)", region = var.region, view = "timeSeries", period = 300
        metrics = [
          ["AWS/EC2", "CPUUtilization", "AutoScalingGroupName", var.asg_name, { stat = "Average", label = "k3s agents (ASG avg)" }],
          [{ expression = "SEARCH('{AWS/EC2,InstanceId} MetricName=\"CPUUtilization\"', 'Average', 300)", id = "all", label = "" }],
        ]
        annotations = { horizontal = [{ label = "alarm", value = var.alert_cpu_pct }] }
      }
    },
    {
      type = "metric", x = 16, y = 8, width = 8, height = 6
      properties = {
        title   = "Node memory used % (CloudWatch agent)", region = var.region, view = "timeSeries", period = 60
        metrics = [[{ expression = "SEARCH('{Platform/Nodes,InstanceId} MetricName=\"mem_used_percent\"', 'Average', 60)", id = "mem", label = "" }]]
      }
    },
    {
      type = "metric", x = 0, y = 14, width = 8, height = 6
      properties = {
        title   = "MySQL replication lag (s)", region = var.region, view = "timeSeries", stat = "Maximum", period = 60
        metrics = [["Platform/MySQL", "ReplicaLagSeconds", "Role", "replica"]]
      }
    },
    {
      type = "metric", x = 8, y = 14, width = 8, height = 6
      properties = {
        title = "MySQL connections", region = var.region, view = "timeSeries", stat = "Maximum", period = 60
        metrics = [
          ["Platform/MySQL", "Connections", "Role", "primary"],
          ["Platform/MySQL", "Connections", "Role", "replica"],
        ]
      }
    },
    {
      type = "metric", x = 16, y = 14, width = 8, height = 6
      properties = {
        title   = "Disk used % (/ and the MySQL data disk /data)", region = var.region, view = "timeSeries", period = 300
        metrics = [[{ expression = "SEARCH('{Platform/Nodes,InstanceId,fstype,path} MetricName=\"disk_used_percent\"', 'Maximum', 300)", id = "disk", label = "" }]]
      }
    },
    {
      type = "alarm", x = 0, y = 20, width = 24, height = 3
      properties = {
        title = "Alarms"
        alarms = [
          aws_cloudwatch_metric_alarm.node_cpu.arn,
          aws_cloudwatch_metric_alarm.http_5xx.arn,
          aws_cloudwatch_metric_alarm.unhealthy_targets.arn,
          aws_cloudwatch_metric_alarm.latency_p95.arn,
          aws_cloudwatch_metric_alarm.replica_lag.arn,
        ]
      }
    },
    {
      type = "log", x = 0, y = 23, width = 24, height = 6
      properties = {
        title  = "App errors (5xx) from the pod logs"
        region = var.region
        view   = "table"
        query  = "SOURCE '${local.logs.app}' | parse @message '\"status\": *,' as status | parse @message '\"request_id\": \"*\"' as request_id | parse @message '\"path\": \"*\"' as path | filter status >= 500 | fields @timestamp, @logStream as node, status, path, request_id | sort @timestamp desc | limit 20"
      }
    },
  ]
}

resource "aws_cloudwatch_dashboard" "platform" {
  dashboard_name = var.prefix
  dashboard_body = jsonencode({ widgets = local.widgets })
}
