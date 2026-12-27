resource "aws_dynamodb_table" "this" {
  name         = "${var.name_prefix}-announcements"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "AnnouncementId"

  attribute {
    name = "AnnouncementId"
    type = "S"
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

data "aws_iam_policy_document" "reader" {
  statement {
    actions   = ["dynamodb:Scan"]
    resources = [aws_dynamodb_table.this.arn]
  }
  statement {
    actions   = ["kms:Decrypt", "kms:DescribeKey"]
    resources = [var.kms_key_arn]
  }
}

data "aws_iam_policy_document" "admin" {
  statement {
    actions   = ["dynamodb:Scan", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem"]
    resources = [aws_dynamodb_table.this.arn]
  }
  statement {
    actions   = ["kms:Decrypt", "kms:GenerateDataKey", "kms:DescribeKey"]
    resources = [var.kms_key_arn]
  }
}

module "reader" {
  source = "../lambda_function"

  function_name      = "${var.name_prefix}-announcement-reader"
  description        = "Returns the active announcement for the Connect announcement module."
  source_dir         = "${path.module}/src"
  handler            = "reader.lambda_handler"
  policy_json        = data.aws_iam_policy_document.reader.json
  kms_key_arn        = var.kms_key_arn
  log_retention_days = var.log_retention_days
  environment        = { TABLE_NAME = aws_dynamodb_table.this.name }
}

module "admin" {
  source = "../lambda_function"

  function_name        = "${var.name_prefix}-announcement-admin"
  description          = "Create, update, list and delete announcements via API Gateway."
  source_dir           = "${path.module}/src"
  handler              = "admin.lambda_handler"
  policy_json          = data.aws_iam_policy_document.admin.json
  kms_key_arn          = var.kms_key_arn
  log_retention_days   = var.log_retention_days
  reserved_concurrency = var.admin_reserved_concurrency
  environment          = { TABLE_NAME = aws_dynamodb_table.this.name }
}

# ---------------------------------------------------------------- API Gateway
resource "aws_api_gateway_rest_api" "this" {
  name        = "${var.name_prefix}-announcement-api"
  description = "Manage contact centre announcements. Requires an API key."

  endpoint_configuration {
    types = ["REGIONAL"]
  }
}

resource "aws_api_gateway_resource" "announcements" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_rest_api.this.root_resource_id
  path_part   = "announcements"
}

resource "aws_api_gateway_resource" "announcement" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_resource.announcements.id
  path_part   = "{id}"
}

locals {
  methods = {
    list   = { resource_id = aws_api_gateway_resource.announcements.id, http_method = "GET" }
    create = { resource_id = aws_api_gateway_resource.announcements.id, http_method = "POST" }
    update = { resource_id = aws_api_gateway_resource.announcement.id, http_method = "PUT" }
    delete = { resource_id = aws_api_gateway_resource.announcement.id, http_method = "DELETE" }
  }
}

resource "aws_api_gateway_method" "this" {
  for_each         = local.methods
  rest_api_id      = aws_api_gateway_rest_api.this.id
  resource_id      = each.value.resource_id
  http_method      = each.value.http_method
  authorization    = "NONE"
  api_key_required = true
}

resource "aws_api_gateway_integration" "this" {
  for_each                = local.methods
  rest_api_id             = aws_api_gateway_rest_api.this.id
  resource_id             = each.value.resource_id
  http_method             = aws_api_gateway_method.this[each.key].http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = module.admin.invoke_arn
}

resource "aws_lambda_permission" "apigw" {
  statement_id  = "AllowApiGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = module.admin.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.this.execution_arn}/*/*"
}

resource "aws_api_gateway_deployment" "this" {
  rest_api_id = aws_api_gateway_rest_api.this.id

  triggers = {
    redeployment = sha1(jsonencode([
      aws_api_gateway_resource.announcements.id,
      aws_api_gateway_resource.announcement.id,
      aws_api_gateway_method.this,
      aws_api_gateway_integration.this,
    ]))
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_cloudwatch_log_group" "api" {
  count             = var.enable_api_access_logs ? 1 : 0
  name              = "/aws/apigateway/${var.name_prefix}-announcement-api"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.kms_key_arn
}

resource "aws_api_gateway_stage" "this" {
  rest_api_id   = aws_api_gateway_rest_api.this.id
  deployment_id = aws_api_gateway_deployment.this.id
  stage_name    = var.stage_name

  dynamic "access_log_settings" {
    for_each = var.enable_api_access_logs ? [1] : []
    content {
      destination_arn = aws_cloudwatch_log_group.api[0].arn
      format = jsonencode({
        requestId = "$context.requestId", ip = "$context.identity.sourceIp",
        method    = "$context.httpMethod", path = "$context.path",
        status    = "$context.status", apiKeyId = "$context.identity.apiKeyId",
        latency   = "$context.responseLatency"
      })
    }
  }
}

resource "aws_api_gateway_method_settings" "all" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  stage_name  = aws_api_gateway_stage.this.stage_name
  method_path = "*/*"

  settings {
    throttling_burst_limit = var.throttle_burst_limit
    throttling_rate_limit  = var.throttle_rate_limit
  }
}

resource "aws_api_gateway_api_key" "this" {
  name    = "${var.name_prefix}-announcement-api-key"
  enabled = true
}

resource "aws_api_gateway_usage_plan" "this" {
  name = "${var.name_prefix}-announcement-usage-plan"

  api_stages {
    api_id = aws_api_gateway_rest_api.this.id
    stage  = aws_api_gateway_stage.this.stage_name
  }

  throttle_settings {
    burst_limit = var.throttle_burst_limit
    rate_limit  = var.throttle_rate_limit
  }

  quota_settings {
    limit  = var.daily_quota
    period = "DAY"
  }
}

resource "aws_api_gateway_usage_plan_key" "this" {
  key_id        = aws_api_gateway_api_key.this.id
  key_type      = "API_KEY"
  usage_plan_id = aws_api_gateway_usage_plan.this.id
}
