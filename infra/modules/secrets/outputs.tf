output "parameter_names" {
  value = concat(
    [for p in aws_ssm_parameter.db : p.name],
    [aws_ssm_parameter.secret_key.name, aws_ssm_parameter.k3s_token.name],
  )
}

output "path_arn" {
  description = "ARN pattern covering only this project's parameters"
  value       = "arn:aws:ssm:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:parameter/${var.prefix}/*"
}

output "path" {
  value = "/${var.prefix}"
}
