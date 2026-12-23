# Exists only during plan/apply: never written to state
ephemeral "random_password" "dms" {
  length           = 24
  override_special = "-_#" # few specials: the password also goes into a DMS endpoint
}

resource "aws_secretsmanager_secret" "dms_source" {
  name                    = "lab/migration/dms-oracle"
  description             = "Oracle user of AWS DMS (source endpoint)"
  kms_key_id              = data.aws_kms_alias.db.target_key_arn
  recovery_window_in_days = 0 # lab only: delete at once
}

resource "aws_secretsmanager_secret_version" "dms_source" {
  secret_id = aws_secretsmanager_secret.dms_source.id
  secret_string_wo = jsonencode({
    username = "dms_user"
    password = ephemeral.random_password.dms.result
    host     = aws_db_instance.oracle.address
    port     = 1521
  })
  secret_string_wo_version = 1 # bump to rotate the password
}
