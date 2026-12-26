data "aws_caller_identity" "current" {}

locals {
  name_prefix = "${var.org}-${var.environment}"
  account_id  = data.aws_caller_identity.current.account_id
}

module "kms" {
  source      = "../kms"
  name_prefix = local.name_prefix
}

module "repeat_caller" {
  source = "../repeat_caller"

  name_prefix         = local.name_prefix
  kms_key_arn         = module.kms.key_arn
  window_seconds      = var.repeat_caller_window_seconds
  max_calls           = var.repeat_caller_max_calls
  block_seconds       = var.repeat_caller_block_seconds
  deletion_protection = var.deletion_protection
  log_retention_days  = var.log_retention_days
}

module "announcements" {
  source = "../announcements"

  name_prefix            = local.name_prefix
  kms_key_arn            = module.kms.key_arn
  enable_api_access_logs = var.enable_api_access_logs
  deletion_protection    = var.deletion_protection
  log_retention_days     = var.log_retention_days
}

module "data_lake" {
  source = "../data_lake"

  name_prefix               = local.name_prefix
  kms_key_arn               = module.kms.key_arn
  repeat_caller_table_name  = module.repeat_caller.table_name
  force_destroy             = var.force_destroy
  log_retention_days        = var.log_retention_days
  lake_formation_admin_arns = var.lake_formation_admin_arns
  share_with_account_id     = var.share_with_account_id
}

module "connect_core" {
  source = "../connect_core"

  name_prefix             = local.name_prefix
  kms_key_arn             = module.kms.key_arn
  ctr_stream_arn          = module.data_lake.ctr_stream_arn
  agent_events_stream_arn = module.data_lake.agent_events_stream_arn
  escalation_phone_number = var.escalation_phone_number
  time_zone               = var.time_zone
  opening_hour            = var.opening_hour
  closing_hour            = var.closing_hour
  create_sample_users     = var.create_sample_users
  force_destroy           = var.force_destroy
}

module "ai_agent" {
  source = "../ai_agent"

  name_prefix          = local.name_prefix
  connect_instance_arn = module.connect_core.instance_arn
  kms_key_arn          = module.kms.key_arn
  force_destroy        = var.force_destroy
}

module "contact_flows" {
  source = "../contact_flows"

  name_prefix                       = local.name_prefix
  account_id                        = local.account_id
  instance_id                       = module.connect_core.instance_id
  instance_arn                      = module.connect_core.instance_arn
  hours_of_operation_id             = module.connect_core.hours_of_operation_id
  phone_number_id                   = module.connect_core.phone_number_id
  escalation_phone_number           = var.escalation_phone_number
  announcement_reader_arn           = module.announcements.reader_function_arn
  announcement_reader_function_name = "${local.name_prefix}-announcement-reader"
  repeat_caller_arn                 = module.repeat_caller.function_arn
  repeat_caller_function_name       = module.repeat_caller.function_name
  menu_bot_alias_arn                = module.ai_agent.menu_bot_alias_arn
  ai_bot_alias_arn                  = module.ai_agent.ai_bot_alias_arn
}

# QuickSight needs an account subscription first, so this is off until an owner is supplied.
module "quicksight" {
  count  = var.quicksight_principal_arn == "" ? 0 : 1
  source = "../quicksight"

  name_prefix           = local.name_prefix
  principal_arn         = var.quicksight_principal_arn
  glue_database_name    = module.data_lake.glue_database_name
  athena_workgroup_name = module.data_lake.athena_workgroup_name
}
