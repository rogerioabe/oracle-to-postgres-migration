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
