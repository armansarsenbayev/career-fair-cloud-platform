output "instance_profile_name" {
  value = data.aws_iam_instance_profile.lab.name
}

output "instance_profile_arn" {
  value = data.aws_iam_instance_profile.lab.arn
}

output "node_policy_json" {
  value = data.aws_iam_policy_document.node.json
}
