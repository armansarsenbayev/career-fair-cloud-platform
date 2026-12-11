output "server_id" {
  value = aws_instance.server.id
}

output "server_ip" {
  value = local.server_ip
}

output "asg_name" {
  value = aws_autoscaling_group.agents.name
}
