locals {
  name_prefix = "${var.project}-${var.environment}"
}

module "database" {
  source                = "../../modules/database"
  name_prefix           = local.name_prefix
  backup_retention_days = 30
}