output "oracle_address" {
  value = aws_db_instance.oracle.address
}

output "oracle_master_secret_arn" {
  value = aws_db_instance.oracle.master_user_secret[0].secret_arn
}

output "dms_secret_arn" {
  value = aws_secretsmanager_secret.dms_source.arn
}

output "oracle_security_group_id" {
  value = aws_security_group.oracle.id
}

output "dms_target_secret_arn" {
  value = aws_secretsmanager_secret.dms_target.arn
}

output "dms_instance_arn" {
  value = aws_dms_replication_instance.lab.replication_instance_arn
}

output "dms_source_endpoint_arn" {
  value = aws_dms_endpoint.source.endpoint_arn
}

output "dms_target_endpoint_arn" {
  value = aws_dms_endpoint.target.endpoint_arn
}

output "dms_task_arn" {
  value = aws_dms_replication_task.helpdesk.replication_task_arn
}
