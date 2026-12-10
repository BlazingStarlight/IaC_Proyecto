data "aws_caller_identity" "current" {}

# Bucket privado de informes
resource "aws_s3_bucket" "informes" {
  bucket        = "${var.name_prefix}-informes-${data.aws_caller_identity.current.account_id}"
  force_destroy = true # solo dev: permite destruir aunque tenga informes
}

resource "aws_s3_bucket_public_access_block" "informes" {
  bucket                  = aws_s3_bucket.informes.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# La Lambda de informes escribe y lee solo en este bucket
resource "aws_iam_role_policy" "informes_s3" {
  name = "s3-informes"
  role = aws_iam_role.lambda["informes"].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:GetObject"]
        Resource = "${aws_s3_bucket.informes.arn}/*"
      },
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = aws_s3_bucket.informes.arn
      }
    ]
  })
}

# Ejecución diaria con EventBridge
resource "aws_cloudwatch_event_rule" "informe_diario" {
  name                = "${var.name_prefix}-informe-diario"
  description         = "Genera el informe de pedidos de los ultimos 30 dias"
  schedule_expression = var.report_schedule
}

resource "aws_cloudwatch_event_target" "informe" {
  rule = aws_cloudwatch_event_rule.informe_diario.name
  arn  = aws_lambda_alias.live["informes"].arn
}

resource "aws_lambda_permission" "eventbridge" {
  statement_id  = "AllowEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.fn["informes"].function_name
  qualifier     = aws_lambda_alias.live["informes"].name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.informe_diario.arn
}