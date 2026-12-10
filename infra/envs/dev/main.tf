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
module "security" {
  source      = "../../modules/security"
  name_prefix = local.name_prefix

  providers = {
    aws.us_east_1 = aws.us_east_1
  }
}

module "frontend" {
  source              = "../../modules/frontend"
  name_prefix         = local.name_prefix
  api_domain          = module.api.api_domain
  api_stage           = module.api.stage_name
  web_acl_arn         = module.security.web_acl_arn
  region              = var.aws_region
  user_pool_id        = module.authentication.user_pool_id
  user_pool_client_id = module.authentication.user_pool_client_id
}
module "monitoring" {
  source         = "../../modules/monitoring"
  name_prefix    = local.name_prefix
  function_names = module.api.function_names
  rest_api_name  = module.api.rest_api_name
  stage_name     = module.api.stage_name
  table_name     = module.database.table_name
  alert_email    = var.alert_email
}