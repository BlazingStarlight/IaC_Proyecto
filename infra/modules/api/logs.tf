resource "aws_cloudwatch_log_group" "lambda" {
  for_each          = local.funciones
  name              = "/aws/lambda/${var.name_prefix}-${each.key}"
  retention_in_days = 14 #Se guardan 14 días, luego se elminan.
}