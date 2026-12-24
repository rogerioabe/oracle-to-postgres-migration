# Replication instance: no inbound rule; outbound only to the two databases and Secrets Manager
resource "aws_security_group" "dms" {
  name        = "lab-dms"
  description = "AWS DMS replication instance"
  vpc_id      = data.aws_vpc.db.id

  tags = { Name = "lab-dms" }
}

resource "aws_security_group" "dms_endpoints" {
  name        = "lab-dms-endpoints"
  description = "Secrets Manager endpoint, reachable only from DMS"
  vpc_id      = data.aws_vpc.db.id

  tags = { Name = "lab-dms-endpoints" }
}

resource "aws_vpc_security_group_egress_rule" "dms_to_oracle" {
  security_group_id            = aws_security_group.dms.id
  referenced_security_group_id = aws_security_group.oracle.id
  ip_protocol                  = "tcp"
  from_port                    = 1521
  to_port                      = 1521
  description                  = "DMS to the Oracle source"
}

resource "aws_vpc_security_group_ingress_rule" "oracle_from_dms" {
  security_group_id            = aws_security_group.oracle.id
  referenced_security_group_id = aws_security_group.dms.id
  ip_protocol                  = "tcp"
  from_port                    = 1521
  to_port                      = 1521
  description                  = "Oracle from DMS"
}

resource "aws_vpc_security_group_egress_rule" "dms_to_pg" {
  security_group_id            = aws_security_group.dms.id
  referenced_security_group_id = data.aws_security_group.db.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  description                  = "DMS to the PostgreSQL target"
}

resource "aws_vpc_security_group_ingress_rule" "pg_from_dms" {
  security_group_id            = data.aws_security_group.db.id
  referenced_security_group_id = aws_security_group.dms.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  description                  = "PostgreSQL from DMS"
}

resource "aws_vpc_security_group_egress_rule" "dms_to_endpoints" {
  security_group_id            = aws_security_group.dms.id
  referenced_security_group_id = aws_security_group.dms_endpoints.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
  description                  = "DMS to Secrets Manager"
}

resource "aws_vpc_security_group_ingress_rule" "endpoints_from_dms" {
  security_group_id            = aws_security_group.dms_endpoints.id
  referenced_security_group_id = aws_security_group.dms.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
  description                  = "HTTPS from DMS"
}

# No internet route in this VPC: DMS reaches Secrets Manager through this endpoint
resource "aws_vpc_endpoint" "secretsmanager" {
  vpc_id              = data.aws_vpc.db.id
  service_name        = "com.amazonaws.${var.region}.secretsmanager"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [data.aws_subnet.db_a.id]
  security_group_ids  = [aws_security_group.dms_endpoints.id]
  private_dns_enabled = true

  tags = { Name = "lab-secretsmanager" }
}

resource "aws_dms_replication_subnet_group" "lab" {
  replication_subnet_group_id          = "lab-dms-subnets"
  replication_subnet_group_description = "DB subnets in two AZs"
  subnet_ids                           = [data.aws_subnet.db_a.id, data.aws_subnet.db_b.id]

  depends_on = [aws_iam_role_policy_attachment.dms_vpc]
}
