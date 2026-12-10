output "api_domain" {
  value = "${aws_api_gateway_rest_api.main.id}.execute-api.${data.aws_region.current.name}.amazonaws.com"
}

output "stage_name" {
  value = aws_api_gateway_stage.main.stage_name
}

output "api_url" {
  value = "https://${aws_api_gateway_rest_api.main.id}.execute-api.${data.aws_region.current.name}.amazonaws.com/${aws_api_gateway_stage.main.stage_name}"
}

output "reports_bucket" {
  value = aws_s3_bucket.informes.id
}

output "function_names" {
  value = { for k, f in aws_lambda_function.fn : k => f.function_name }
}

output "rest_api_name" {
  value = aws_api_gateway_rest_api.main.name
}