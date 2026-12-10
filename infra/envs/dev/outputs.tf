output "tabla_dynamodb" {
  value = module.database.table_name
}
output "user_pool_id" {
  value = module.authentication.user_pool_id
}

output "user_pool_client_id" {
  value = module.authentication.user_pool_client_id
}
output "api_url" {
  value = module.api.api_url
}
output "cloudfront_url" {
  value = "https://${module.frontend.domain_name}"
}

output "frontend_bucket" {
  value = module.frontend.bucket_name
}

output "cloudfront_distribution_id" {
  value = module.frontend.distribution_id
}
output "reports_bucket" {
  value = module.api.reports_bucket
}