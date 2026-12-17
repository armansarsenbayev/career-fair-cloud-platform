output "vpc_id" {
  value = module.network.vpc_id
}

output "subnets" {
  description = "Subnet name => CIDR / AZ / id"
  value       = module.network.subnets
}

output "nat_public_ip" {
  value = module.network.nat_public_ip
}

output "security_groups" {
  value = module.security.ids
}

output "bucket" {
  value = module.storage.bucket_name
}

output "ssm_parameters" {
  description = "Names only, never values"
  value       = module.secrets.parameter_names
}

output "instance_profile" {
  value = module.iam.instance_profile_name
}

output "least_privilege_policy_json" {
  description = "The policy the nodes would get in a real account instead of LabRole"
  value       = module.iam.node_policy_json
}

output "db" {
  description = "MySQL servers: private IPs only"
  value = {
    primary_ip   = module.database.primary_ip
    replica_ip   = module.database.replica_ip
    instance_ids = module.database.instance_ids
    data_volumes = module.database.data_volume_ids
    public_ips   = module.database.public_ips
  }
}

output "app_url" {
  description = "Open in a browser (self-signed certificate: accept the warning)"
  value       = "https://${module.alb.dns_name}"
}

output "ecr_repository_url" {
  value = module.registry.repository_url
}

output "cluster" {
  value = {
    server_id = module.cluster.server_id
    server_ip = module.cluster.server_ip
    asg_name  = module.cluster.asg_name
  }
}

output "monitoring" {
  value = {
    dashboard_url = module.monitoring.dashboard_url
    sns_topic     = module.monitoring.sns_topic_arn
    log_groups    = module.monitoring.log_groups
  }
}
