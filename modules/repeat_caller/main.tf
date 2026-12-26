resource "aws_dynamodb_table" "this" {
  name         = "${var.name_prefix}-repeat-callers"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "PhoneNumber"

  attribute {
    name = "PhoneNumber"
    type = "S"
  }

  ttl {
    attribute_name = "ExpiresAt"
    enabled        = true
  }

  point_in_time_recovery {
    enabled = true
  }

  server_side_encryption {
    enabled     = true
    kms_key_arn = var.kms_key_arn
  }

  deletion_protection_enabled = var.deletion_protection
}

data "aws_iam_policy_document" "lambda" {
  statement {
    actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem"]
    resources = [aws_dynamodb_table.this.arn]
  }
  statement {
    actions   = ["kms:Decrypt", "kms:GenerateDataKey", "kms:DescribeKey"]
    resources = [var.kms_key_arn]
  }
}

module "lambda" {
  source = "../lambda_function"

  function_name        = "${var.name_prefix}-repeat-caller"
  description          = "Counts calls per number and blocks repeat callers."
  source_dir           = "${path.module}/src"
  policy_json          = data.aws_iam_policy_document.lambda.json
  kms_key_arn          = var.kms_key_arn
  log_retention_days   = var.log_retention_days
  reserved_concurrency = var.reserved_concurrency

  environment = {
    TABLE_NAME     = aws_dynamodb_table.this.name
    WINDOW_SECONDS = tostring(var.window_seconds)
    MAX_CALLS      = tostring(var.max_calls)
    BLOCK_SECONDS  = tostring(var.block_seconds)
  }
}
