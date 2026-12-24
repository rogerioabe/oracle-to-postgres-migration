# CA of the RDS certificates: the target endpoint verifies the server (verify-full)
resource "aws_dms_certificate" "rds_ca" {
  certificate_id  = "lab-rds-ca-eu-north-1"
  certificate_pem = file("${path.module}/certs/eu-north-1-bundle.pem")
}

resource "aws_dms_replication_instance" "lab" {
  replication_instance_id     = "lab-dms"
  replication_instance_class  = "dms.t3.small"
  engine_version              = var.dms_engine_version
  allocated_storage           = 20
  kms_key_arn                 = data.aws_kms_alias.db.target_key_arn
  replication_subnet_group_id = aws_dms_replication_subnet_group.lab.id
  vpc_security_group_ids      = [aws_security_group.dms.id]
  publicly_accessible         = false
  multi_az                    = false
  auto_minor_version_upgrade  = false
  apply_immediately           = true

  depends_on = [
    aws_iam_role_policy_attachment.dms_vpc,
    aws_iam_role_policy_attachment.dms_cloudwatch,
  ]
}

resource "aws_dms_endpoint" "source" {
  endpoint_id                     = "lab-oracle-source"
  endpoint_type                   = "source"
  engine_name                     = "oracle"
  database_name                   = "LEGACY"
  secrets_manager_arn             = aws_secretsmanager_secret.dms_source.arn
  secrets_manager_access_role_arn = aws_iam_role.dms_secrets.arn
  ssl_mode                        = "none" # encryption by Oracle NNE (required on the server)
  kms_key_arn                     = data.aws_kms_alias.db.target_key_arn
}

resource "aws_dms_endpoint" "target" {
  endpoint_id                     = "lab-postgres-target"
  endpoint_type                   = "target"
  engine_name                     = "postgres"
  database_name                   = "helpdesk"
  secrets_manager_arn             = aws_secretsmanager_secret.dms_target.arn
  secrets_manager_access_role_arn = aws_iam_role.dms_secrets.arn
  ssl_mode                        = "verify-full"
  certificate_arn                 = aws_dms_certificate.rds_ca.certificate_arn
  kms_key_arn                     = data.aws_kms_alias.db.target_key_arn
}

resource "aws_dms_replication_task" "helpdesk" {
  replication_task_id       = "helpdesk-full-load-cdc"
  migration_type            = "full-load-and-cdc"
  replication_instance_arn  = aws_dms_replication_instance.lab.replication_instance_arn
  source_endpoint_arn       = aws_dms_endpoint.source.endpoint_arn
  target_endpoint_arn       = aws_dms_endpoint.target.endpoint_arn
  table_mappings            = file("${path.module}/table-mappings.json")
  replication_task_settings = file("${path.module}/task-settings.json")
  start_replication_task    = false # started by hand, after the connection tests
}
