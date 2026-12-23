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
