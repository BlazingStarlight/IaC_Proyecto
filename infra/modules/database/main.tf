# Tabla única. Patrones de acceso:
#   PRODUCTO#<id>  / META                         -> producto
#   SUCURSAL#<id>  / META                         -> sucursal
#   SUCURSAL#<id>  / STOCK#<id_producto>          -> inventario por sucursal
#   SUCURSAL#<id>  / PEDIDO#<fecha>#<id_pedido>   -> pedido
#   GSI1 (GSI1PK, GSI1SK): listar productos y consultar pedidos por fecha (informes)
resource "aws_dynamodb_table" "main" {
  name         = "${var.name_prefix}-tabla"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "PK"
  range_key    = "SK"

  attribute {
    name = "PK"
    type = "S"
  }
  attribute {
    name = "SK"
    type = "S"
  }
  attribute {
    name = "GSI1PK"
    type = "S"
  }
  attribute {
    name = "GSI1SK"
    type = "S"
  }

  global_secondary_index {
    name            = "GSI1"
    hash_key        = "GSI1PK"
    range_key       = "GSI1SK"
    projection_type = "ALL"
  }
}

# ---------- AWS Backup: diario, retención 30 días ----------
resource "aws_backup_vault" "main" {
  name          = "${var.name_prefix}-vault"
  force_destroy = true # Permite destruir aunque haya respaldos, te odio AWS.
}

resource "aws_backup_plan" "diario" {
  name = "${var.name_prefix}-respaldo-diario"

  rule {
    rule_name         = "diario-30-dias"
    target_vault_name = aws_backup_vault.main.name
    schedule          = "cron(0 5 * * ? *)" # 05:00 UTC = 00:00 en Lima

    lifecycle {
      delete_after = var.backup_retention_days
    }
  }
}

resource "aws_iam_role" "backup" {
  name = "${var.name_prefix}-backup-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "backup.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "backup" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_iam_role_policy_attachment" "restore" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores"
}

resource "aws_backup_selection" "tabla" {
  name         = "${var.name_prefix}-seleccion-tabla"
  iam_role_arn = aws_iam_role.backup.arn
  plan_id      = aws_backup_plan.diario.id
  resources    = [aws_dynamodb_table.main.arn]
}

