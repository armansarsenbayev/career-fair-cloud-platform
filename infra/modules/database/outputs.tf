output "primary_ip" {
  value = local.ips["primary"]
}

output "replica_ip" {
  value = local.ips["replica"]
}

output "instance_ids" {
  value = { for role, i in aws_instance.db : role => i.id }
}

output "data_volume_ids" {
  value = { for role, v in aws_ebs_volume.data : role => v.id }
}

output "public_ips" {
  description = "Must be empty: the database has no public address"
  value       = { for role, i in aws_instance.db : role => i.public_ip }
}
