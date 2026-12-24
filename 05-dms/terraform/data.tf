data "aws_vpc" "db" {
  tags = { Name = "lab-db-vpc" }
}

data "aws_security_group" "app" {
  vpc_id = data.aws_vpc.db.id
  name   = "lab-app"
}

data "aws_db_subnet_group" "db" {
  name = "lab-db-subnets"
}

data "aws_kms_alias" "db" {
  name = "alias/lab-db"
}

data "aws_security_group" "db" {
  vpc_id = data.aws_vpc.db.id
  name   = "lab-db"
}

data "aws_subnet" "db_a" {
  vpc_id = data.aws_vpc.db.id
  tags   = { Name = "lab-db-a" }
}

data "aws_subnet" "db_b" {
  vpc_id = data.aws_vpc.db.id
  tags   = { Name = "lab-db-b" }
}

# The RDS PostgreSQL target from lab-dba (enable_rds = true)
data "aws_db_instance" "pg" {
  db_instance_identifier = "lab-pg"
}

