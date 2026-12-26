data "aws_caller_identity" "current" {}

locals {
  account_id   = data.aws_caller_identity.current.account_id
  kb_prefix    = "knowledge-base/"
  sample_files = fileset("${path.module}/sample_kb", "*.txt")
}

# AppIntegrations reads the knowledge base files, so it needs bucket access.
data "aws_iam_policy_document" "kb_bucket" {
  statement {
    sid       = "AllowAppIntegrationsRead"
    actions   = ["s3:ListBucket", "s3:GetObject", "s3:GetBucketLocation"]
    resources = ["arn:aws:s3:::${var.name_prefix}-${local.account_id}-knowledge-base", "arn:aws:s3:::${var.name_prefix}-${local.account_id}-knowledge-base/*"]
    principals {
      type        = "Service"
      identifiers = ["app-integrations.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

# SSE-S3 (no key ARN): AppIntegrations reads these objects without needing key grants.
module "kb_bucket" {
  source = "../s3_bucket"

  bucket_name       = "${var.name_prefix}-${local.account_id}-knowledge-base"
  kms_key_arn       = null
  force_destroy     = var.force_destroy
  extra_policy_json = data.aws_iam_policy_document.kb_bucket.json
}

resource "aws_s3_object" "sample" {
  for_each     = local.sample_files
  bucket       = module.kb_bucket.bucket_id
  key          = "${local.kb_prefix}${each.value}"
  source       = "${path.module}/sample_kb/${each.value}"
  etag         = filemd5("${path.module}/sample_kb/${each.value}")
  content_type = "text/plain"
}

resource "aws_cloudformation_stack" "ai_agent" {
  name          = "${var.name_prefix}-ai-agent"
  template_body = file("${path.module}/template.yaml")
  capabilities  = ["CAPABILITY_NAMED_IAM"]

  parameters = {
    NamePrefix          = var.name_prefix
    ConnectInstanceArn  = var.connect_instance_arn
    KnowledgeBaseBucket = module.kb_bucket.bucket_id
    KnowledgeBasePrefix = local.kb_prefix
    KmsKeyArn           = var.kms_key_arn
    FirstExecutionFrom  = var.first_sync_from
  }

  depends_on = [aws_s3_object.sample]
}
