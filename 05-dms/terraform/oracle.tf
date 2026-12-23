# Oracle source: reachable only from the app tier (the Session Manager tunnel);
# DMS gets its own rule in lesson 26b
resource "aws_security_group" "oracle" {
  name        = "lab-oracle"
  description = "Oracle source, reachable only from inside the VPC"
  vpc_id      = data.aws_vpc.db.id

  tags = { Name = "lab-oracle" }
}

resource "aws_vpc_security_group_ingress_rule" "oracle_from_app" {
  security_group_id            = aws_security_group.oracle.id
  referenced_security_group_id = data.aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = 1521
  to_port                      = 1521
  description                  = "Oracle from the app tier"
}

resource "aws_vpc_security_group_egress_rule" "app_to_oracle" {
  security_group_id            = data.aws_security_group.app.id
  referenced_security_group_id = aws_security_group.oracle.id
  ip_protocol                  = "tcp"
  from_port                    = 1521
  to_port                      = 1521
  description                  = "App to the Oracle source"
}

# Native Network Encryption: the server refuses any client that doesn't encrypt
resource "aws_db_option_group" "oracle" {
  name                 = "lab-oracle-se2-19"
  engine_name          = "oracle-se2"
  major_engine_version = "19"

  option {
    option_name = "NATIVE_NETWORK_ENCRYPTION"

    option_settings {
      name  = "SQLNET.ENCRYPTION_SERVER"
      value = "REQUIRED"
    }
    option_settings {
      name  = "SQLNET.ENCRYPTION_TYPES_SERVER"
      value = "AES256"
    }
    option_settings {
      name  = "SQLNET.CRYPTO_CHECKSUM_SERVER"
      value = "REQUIRED"
    }
    option_settings {
      name  = "SQLNET.CRYPTO_CHECKSUM_TYPES_SERVER"
      value = "SHA256"
    }
  }
}

resource "aws_db_instance" "oracle" {
  identifier     = "lab-oracle"
  engine         = "oracle-se2" # non-CDB: LogMiner can't connect to a PDB
  engine_version = var.oracle_engine_version
  license_model  = "license-included"
  instance_class = "db.t3.small"

  db_name            = "LEGACY"
  character_set_name = "AL32UTF8"

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true
  kms_key_id        = data.aws_kms_alias.db.target_key_arn

  db_subnet_group_name   = data.aws_db_subnet_group.db.name
  vpc_security_group_ids = [aws_security_group.oracle.id]
  publicly_accessible    = false
  option_group_name      = aws_db_option_group.oracle.name

  username                      = "oraadmin"
  manage_master_user_password   = true
  master_user_secret_kms_key_id = data.aws_kms_alias.db.target_key_arn

  # Automated backups put RDS for Oracle in ARCHIVELOG mode: CDC reads the archived redo
  backup_retention_period    = 1
  auto_minor_version_upgrade = false # the version stays pinned during the migration

  multi_az = false

  # Lab only. In production: deletion_protection = true and a final snapshot.
  deletion_protection = false
  skip_final_snapshot = true
  apply_immediately   = true
}
