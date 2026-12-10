data "aws_region" "current" {}

locals {
  # Una Lambda por responsabilidad (informes se añade en el paso 7)
  funciones = {
    productos = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:Query"]
    pedidos   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:Query", "dynamodb:ConditionCheckItem"]
    informes  = ["dynamodb:Query"]
  }

  # ruta /api/<clave>  ->  Lambda que la atiende
  rutas = {
    productos  = "productos"
    sucursales = "productos"
    inventario = "productos"
    pedidos    = "pedidos"
    informes   = "informes"
  }

  # cada ruta expone /api/<x> y /api/<x>/{proxy+}
  recursos = merge(
    { for k, fn in local.rutas : k => { id = aws_api_gateway_resource.base[k].id, fn = fn } },
    { for k, fn in local.rutas : "${k}-proxy" => { id = aws_api_gateway_resource.proxy[k].id, fn = fn } }
  )
}

# ---------- Lambdas ----------
data "archive_file" "lambda" {
  for_each    = local.funciones
  type        = "zip"
  output_path = "${path.module}/${each.key}.zip"

  source {
    content  = file("${var.lambdas_dir}/${each.key}/handler.py")
    filename = "handler.py"
  }
  source {
    content  = file("${var.lambdas_dir}/common/common.py")
    filename = "common.py"
  }
}

resource "aws_iam_role" "lambda" {
  for_each = local.funciones
  name     = "${var.name_prefix}-${each.key}-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "logs" {
  for_each   = local.funciones
  role       = aws_iam_role.lambda[each.key].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# Mínimo privilegio: solo la tabla del proyecto y solo las acciones necesarias
resource "aws_iam_role_policy" "dynamodb" {
  for_each = local.funciones
  name     = "dynamodb"
  role     = aws_iam_role.lambda[each.key].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = each.value
      Resource = [var.table_arn, "${var.table_arn}/index/*"]
    }]
  })
}

resource "aws_lambda_function" "fn" {
  for_each         = local.funciones
  function_name    = "${var.name_prefix}-${each.key}"
  role             = aws_iam_role.lambda[each.key].arn
  runtime          = "python3.12"
  handler          = "handler.handler"
  filename         = data.archive_file.lambda[each.key].output_path
  source_code_hash = data.archive_file.lambda[each.key].output_base64sha256
  timeout          = 10
  memory_size      = 256
  publish          = true

    environment {
    variables = {
      TABLE_NAME     = var.table_name
      REPORTS_BUCKET = aws_s3_bucket.informes.id
    }
  }

    depends_on = [aws_iam_role_policy_attachment.logs, aws_cloudwatch_log_group.lambda]
}

resource "aws_lambda_alias" "live" {
  for_each         = local.funciones
  name             = "live"
  function_name    = aws_lambda_function.fn[each.key].function_name
  function_version = aws_lambda_function.fn[each.key].version
}

# ---------- API Gateway (REST) ----------
resource "aws_api_gateway_rest_api" "main" {
  name = "${var.name_prefix}-api"

  endpoint_configuration {
    types = ["REGIONAL"]
  }
}

resource "aws_api_gateway_authorizer" "cognito" {
  name            = "cognito"
  rest_api_id     = aws_api_gateway_rest_api.main.id
  type            = "COGNITO_USER_POOLS"
  provider_arns   = [var.user_pool_arn]
  identity_source = "method.request.header.Authorization"
}

resource "aws_api_gateway_resource" "api" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_rest_api.main.root_resource_id
  path_part   = "api"
}

resource "aws_api_gateway_resource" "base" {
  for_each    = local.rutas
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.api.id
  path_part   = each.key
}

resource "aws_api_gateway_resource" "proxy" {
  for_each    = local.rutas
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.base[each.key].id
  path_part   = "{proxy+}"
}

resource "aws_api_gateway_method" "any" {
  for_each      = local.recursos
  rest_api_id   = aws_api_gateway_rest_api.main.id
  resource_id   = each.value.id
  http_method   = "ANY"
  authorization = "COGNITO_USER_POOLS"
  authorizer_id = aws_api_gateway_authorizer.cognito.id
}

resource "aws_api_gateway_integration" "lambda" {
  for_each                = local.recursos
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = each.value.id
  http_method             = aws_api_gateway_method.any[each.key].http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_alias.live[each.value.fn].invoke_arn
}

resource "aws_lambda_permission" "apigw" {
  for_each      = local.funciones
  statement_id  = "AllowAPIGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.fn[each.key].function_name
  qualifier     = aws_lambda_alias.live[each.key].name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.main.execution_arn}/*/*"
}

resource "aws_api_gateway_deployment" "main" {
  rest_api_id = aws_api_gateway_rest_api.main.id

  triggers = {
    redeploy = sha1(jsonencode([
      aws_api_gateway_resource.base,
      aws_api_gateway_resource.proxy,
      aws_api_gateway_method.any,
      aws_api_gateway_integration.lambda,
    ]))
  }

  lifecycle {
    create_before_destroy = true
  }

  depends_on = [aws_api_gateway_integration.lambda]
}

resource "aws_api_gateway_stage" "main" {
  stage_name    = var.stage_name
  rest_api_id   = aws_api_gateway_rest_api.main.id
  deployment_id = aws_api_gateway_deployment.main.id
}