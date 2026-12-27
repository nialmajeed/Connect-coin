data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  db_name    = replace("${var.name_prefix}_lake", "-", "_")

  streams = {
    ctr           = { description = "Connect contact trace records", sensitive_note = "CustomerEndpoint hashed" }
    agent_events  = { description = "Connect agent events", sensitive_note = "none" }
    repeat_caller = { description = "Repeat caller table change events", sensitive_note = "PhoneNumber hashed" }
  }

  address_struct = "struct<address:string,type:string>"

  tables = {
    ctr = {
      columns = {
        contactid                  = "string"
        channel                    = "string"
        initiationmethod           = "string"
        initiationtimestamp        = "string"
        connectedtosystemtimestamp = "string"
        disconnecttimestamp        = "string"
        disconnectreason           = "string"
        customerendpoint           = local.address_struct
        systemendpoint             = local.address_struct
        transferredtoendpoint      = local.address_struct
        queue                      = "struct<name:string,arn:string,enqueuetimestamp:string,duration:int>"
        agent                      = "struct<arn:string,username:string>"
        attributes                 = "map<string,string>"
      }
      prefix = "ctr"
    }
    agent_events = {
      columns = {
        eventid              = "string"
        eventtimestamp       = "string"
        eventtype            = "string"
        instancearn          = "string"
        currentagentsnapshot = "struct<agentstatus:struct<name:string,starttimestamp:string>>"
      }
      prefix = "agent-events"
    }
    repeat_caller = {
      columns = {
        eventname = "string"
        dynamodb  = "struct<approximatecreationdatetime:bigint,keys:struct<phonenumber:struct<s:string>>,newimage:struct<phonenumber:struct<s:string>,numberofcalls:struct<n:string>,windowstart:struct<n:string>,blockeduntil:struct<n:string>>>"
      }
      prefix = "repeat-callers"
    }
  }
}

# ------------------------------------------------------------------ storage
module "lake_bucket" {
  source = "../s3_bucket"

  bucket_name   = "${var.name_prefix}-${local.account_id}-data-lake"
  kms_key_arn   = var.kms_key_arn
  force_destroy = var.force_destroy
}

module "athena_results_bucket" {
  source = "../s3_bucket"

  bucket_name     = "${var.name_prefix}-${local.account_id}-athena-results"
  kms_key_arn     = var.kms_key_arn
  force_destroy   = var.force_destroy
  expiration_days = 30
}

# ------------------------------------------------------------------ streams
resource "aws_kinesis_stream" "this" {
  for_each = local.streams

  name             = "${var.name_prefix}-${replace(each.key, "_", "-")}"
  retention_period = 24
  encryption_type  = "KMS"
  kms_key_id       = var.kms_key_arn

  stream_mode_details {
    stream_mode = "ON_DEMAND"
  }
}

resource "aws_dynamodb_kinesis_streaming_destination" "repeat_caller" {
  stream_arn = aws_kinesis_stream.this["repeat_caller"].arn
  table_name = var.repeat_caller_table_name
}

# --------------------------------------------------- phone number hashing
resource "random_password" "salt" {
  length  = 48
  special = false
}

resource "aws_secretsmanager_secret" "salt" {
  name                    = "${var.name_prefix}/phone-hash-salt"
  description             = "Salt used to hash phone numbers before they enter the data lake."
  kms_key_id              = var.kms_key_arn
  recovery_window_in_days = var.force_destroy ? 0 : 30
}

resource "aws_secretsmanager_secret_version" "salt" {
  secret_id     = aws_secretsmanager_secret.salt.id
  secret_string = random_password.salt.result
}

data "aws_iam_policy_document" "transform" {
  statement {
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_secretsmanager_secret.salt.arn]
  }
  statement {
    actions   = ["kms:Decrypt"]
    resources = [var.kms_key_arn]
  }
}

module "transform" {
  source = "../lambda_function"

  function_name      = "${var.name_prefix}-lake-transform"
  description        = "Hashes phone numbers in records headed for the data lake."
  source_dir         = "${path.module}/src"
  handler            = "transform.lambda_handler"
  policy_json        = data.aws_iam_policy_document.transform.json
  kms_key_arn        = var.kms_key_arn
  timeout            = 60
  log_retention_days = var.log_retention_days
  environment        = { SALT_SECRET_ARN = aws_secretsmanager_secret.salt.arn }
}

# ------------------------------------------------------------------ firehose
data "aws_iam_policy_document" "firehose_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["firehose.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "sts:ExternalId"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "firehose" {
  name               = "${var.name_prefix}-firehose-role"
  assume_role_policy = data.aws_iam_policy_document.firehose_assume.json
}

resource "aws_cloudwatch_log_group" "firehose" {
  name              = "/aws/kinesisfirehose/${var.name_prefix}"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.kms_key_arn
}

resource "aws_cloudwatch_log_stream" "firehose" {
  name           = "delivery"
  log_group_name = aws_cloudwatch_log_group.firehose.name
}

data "aws_iam_policy_document" "firehose" {
  statement {
    actions   = ["kinesis:DescribeStream", "kinesis:DescribeStreamSummary", "kinesis:GetShardIterator", "kinesis:GetRecords", "kinesis:ListShards"]
    resources = [for s in aws_kinesis_stream.this : s.arn]
  }
  statement {
    actions   = ["s3:AbortMultipartUpload", "s3:GetBucketLocation", "s3:GetObject", "s3:ListBucket", "s3:ListBucketMultipartUploads", "s3:PutObject"]
    resources = [module.lake_bucket.bucket_arn, "${module.lake_bucket.bucket_arn}/*"]
  }
  statement {
    actions   = ["lambda:InvokeFunction", "lambda:GetFunctionConfiguration"]
    resources = ["${module.transform.function_arn}:*"]
  }
  statement {
    actions   = ["kms:Decrypt", "kms:GenerateDataKey", "kms:DescribeKey"]
    resources = [var.kms_key_arn]
  }
  statement {
    actions   = ["logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.firehose.arn}:*"]
  }
}

resource "aws_iam_role_policy" "firehose" {
  name   = "delivery"
  role   = aws_iam_role.firehose.id
  policy = data.aws_iam_policy_document.firehose.json
}

resource "aws_kinesis_firehose_delivery_stream" "this" {
  for_each = local.streams

  name        = "${var.name_prefix}-${replace(each.key, "_", "-")}-to-lake"
  destination = "extended_s3"

  kinesis_source_configuration {
    kinesis_stream_arn = aws_kinesis_stream.this[each.key].arn
    role_arn           = aws_iam_role.firehose.arn
  }

  extended_s3_configuration {
    role_arn            = aws_iam_role.firehose.arn
    bucket_arn          = module.lake_bucket.bucket_arn
    prefix              = "${local.tables[each.key].prefix}/dt=!{timestamp:yyyy-MM-dd}/"
    error_output_prefix = "errors/${local.tables[each.key].prefix}/!{firehose:error-output-type}/dt=!{timestamp:yyyy-MM-dd}/"
    buffering_size      = 64
    buffering_interval  = 300
    compression_format  = "GZIP"
    kms_key_arn         = var.kms_key_arn

    processing_configuration {
      enabled = true
      processors {
        type = "Lambda"
        parameters {
          parameter_name  = "LambdaArn"
          parameter_value = "${module.transform.function_arn}:$LATEST"
        }
      }
    }

    cloudwatch_logging_options {
      enabled         = true
      log_group_name  = aws_cloudwatch_log_group.firehose.name
      log_stream_name = aws_cloudwatch_log_stream.firehose.name
    }
  }

  depends_on = [aws_iam_role_policy.firehose]
}

# --------------------------------------------------------------- glue + athena
resource "aws_glue_catalog_database" "this" {
  name        = local.db_name
  description = "Contact centre data lake for ${var.name_prefix}."
}

resource "aws_glue_catalog_table" "this" {
  for_each = local.tables

  name          = each.key
  database_name = aws_glue_catalog_database.this.name
  table_type    = "EXTERNAL_TABLE"

  parameters = {
    "classification"              = "json"
    "EXTERNAL"                    = "TRUE"
    "projection.enabled"          = "true"
    "projection.dt.type"          = "date"
    "projection.dt.format"        = "yyyy-MM-dd"
    "projection.dt.range"         = "2024-01-01,NOW"
    "projection.dt.interval"      = "1"
    "projection.dt.interval.unit" = "DAYS"
    "storage.location.template"   = "s3://${module.lake_bucket.bucket_id}/${each.value.prefix}/dt=$${dt}/"
  }

  partition_keys {
    name = "dt"
    type = "string"
  }

  storage_descriptor {
    location      = "s3://${module.lake_bucket.bucket_id}/${each.value.prefix}/"
    input_format  = "org.apache.hadoop.mapred.TextInputFormat"
    output_format = "org.apache.hadoop.hive.ql.io.HiveIgnoreKeyTextOutputFormat"

    ser_de_info {
      serialization_library = "org.openx.data.jsonserde.JsonSerDe"
      parameters = {
        "ignore.malformed.json" = "true"
      }
    }

    dynamic "columns" {
      for_each = each.value.columns
      content {
        name = columns.key
        type = columns.value
      }
    }
  }
}

resource "aws_athena_workgroup" "this" {
  name          = "${var.name_prefix}-analytics"
  force_destroy = var.force_destroy

  configuration {
    enforce_workgroup_configuration    = true
    publish_cloudwatch_metrics_enabled = true
    bytes_scanned_cutoff_per_query     = var.athena_scan_limit_bytes

    result_configuration {
      output_location = "s3://${module.athena_results_bucket.bucket_id}/results/"
      encryption_configuration {
        encryption_option = "SSE_KMS"
        kms_key_arn       = var.kms_key_arn
      }
    }
  }
}

# --------------------------------------------------------------- lake formation
resource "aws_lakeformation_resource" "lake" {
  arn                     = module.lake_bucket.bucket_arn
  use_service_linked_role = true
}

# Optional: replace the account's Lake Formation administrators. This setting is
# account-wide, so it is only managed when administrators are supplied.
resource "aws_lakeformation_data_lake_settings" "this" {
  count  = length(var.lake_formation_admin_arns) > 0 ? 1 : 0
  admins = var.lake_formation_admin_arns
}

# Optional: share read access to the catalog with another AWS account. Lake
# Formation creates the AWS RAM resource share for cross-account grants.
resource "aws_lakeformation_permissions" "share_database" {
  count       = var.share_with_account_id == "" ? 0 : 1
  principal   = var.share_with_account_id
  permissions = ["DESCRIBE"]

  permissions_with_grant_option = ["DESCRIBE"]

  database {
    name = aws_glue_catalog_database.this.name
  }

  depends_on = [aws_lakeformation_data_lake_settings.this]
}

resource "aws_lakeformation_permissions" "share_tables" {
  count       = var.share_with_account_id == "" ? 0 : 1
  principal   = var.share_with_account_id
  permissions = ["SELECT", "DESCRIBE"]

  permissions_with_grant_option = ["SELECT", "DESCRIBE"]

  table {
    database_name = aws_glue_catalog_database.this.name
    wildcard      = true
  }

  depends_on = [aws_lakeformation_data_lake_settings.this]
}
