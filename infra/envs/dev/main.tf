locals {
  name_prefix = "${var.project}-${var.environment}"
}

module "database" {
  source                = "../../modules/database"
  name_prefix           = local.name_prefix
  backup_retention_days = 30
}
module "authentication" {
  source      = "../../modules/authentication"
  name_prefix = local.name_prefix
}
module "api" {
  source        = "../../modules/api"
  name_prefix   = local.name_prefix
  table_name    = module.database.table_name
  table_arn     = module.database.table_arn
  user_pool_arn = module.authentication.user_pool_arn
  lambdas_dir   = abspath("${path.root}/../../../backend/lambdas")
}