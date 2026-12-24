# variables.tf
variable "region" {
  description = "AWS region (the project's home region)"
  type        = string
  default     = "eu-north-1"
}

variable "oracle_engine_version" {
  description = "RDS for Oracle 19c release update, pinned for the whole migration"
  type        = string
}

variable "dms_engine_version" {
  description = "AWS DMS replication engine version, pinned for the whole migration"
  type        = string
}
