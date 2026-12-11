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
