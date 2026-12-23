# providers.tf
provider "aws" {
  region  = var.region
  profile = "tf"

  default_tags {
    tags = {
      Project   = "oracle-to-postgres-migration"
      ManagedBy = "terraform"
      Lesson    = "26a"
    }
  }
}
