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