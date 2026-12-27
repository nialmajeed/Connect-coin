data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  weekdays   = ["MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY"]

  # Permission names: https://docs.aws.amazon.com/connect/latest/adminguide/security-profile-list.html
  agent_permissions = [
    "BasicAgentAccess",
    "OutboundCallAccess",
    "TransferDestinations.View",
    "ContactAttributes.View",
    "RealtimeContactLens.View",
  ]

  manager_permissions = concat(local.agent_permissions, [
    "AccessMetrics",
    "AccessMetrics.RealTimeMetrics.Access",
    "AccessMetrics.HistoricalMetrics.Access",
    "AccessMetrics.AgentActivityAudit.Access",
    "AccessMetrics.Dashboards.Access",
    "ContactSearch.View",
    "ContactSearchWithKeywords.Access",
    "ContactSearchWithKeywords.View",
    "CallRecordings.Redacted.Access",
    "CallRecordings.Unredacted.Access",
    "ContactTranscripts.Unredacted.Access",
    "GraphTrends.View",
    "ContactLensPostContactSummary.View",
    "ManagerListenIn",
    "Users.View",
    "Users.Edit",
    "RoutingPolicies.View",
    "Queues.View",
    "HoursOfOperation.View",
    "ContactFlows.View",
    "ContactFlowModules.View",
    "AgentGrouping.View",
    "AgentStates.View",
    "AgentTimeCard.View",
    "MetricsReports.View",
    "MetricsReports.Create",
    "MetricsReports.Share",
    "MetricsReports.Edit",
  ])

  quality_analyst_permissions = [
    "BasicAgentAccess",
    "AccessMetrics",
    "AccessMetrics.HistoricalMetrics.Access",
    "AccessMetrics.Dashboards.Access",
    "ContactSearch.View",
    "ContactSearchWithKeywords.Access",
    "ContactSearchWithKeywords.View",
    "ContactSearchWithCharacteristics.Access",
    "ContactSearchWithCharacteristics.View",
    "ContactAttributes.View",
    "CallRecordings.Redacted.Access",
    "CallRecordings.Unredacted.Access",
    "ContactTranscripts.Unredacted.Access",
    "GraphTrends.View",
    "ContactLensPostContactSummary.View",
    "ContactLensCustomVocabulary.View",
    "MetricsReports.View",
  ]

  admin_permissions = concat(local.manager_permissions, [
    "Users.Create",
    "Users.Delete",
    "Users.EditPermission",
    "SecurityProfiles.Create",
    "SecurityProfiles.Edit",
    "SecurityProfiles.View",
    "SecurityProfiles.Delete",
    "RoutingPolicies.Create",
    "RoutingPolicies.Edit",
    "Queues.Create",
    "Queues.Edit",
    "Queues.EnableAndDisable",
    "HoursOfOperation.Create",
    "HoursOfOperation.Edit",
    "HoursOfOperation.Delete",
    "ContactFlows.Create",
    "ContactFlows.Edit",
    "ContactFlows.Publish",
    "ContactFlows.View",
    "ContactFlows.Delete",
    "ContactFlowModules.Create",
    "ContactFlowModules.Edit",
    "ContactFlowModules.Publish",
    "ContactFlowModules.Delete",
    "Prompts.Create",
    "Prompts.Edit",
    "Prompts.View",
    "PhoneNumbers.View",
    "PhoneNumbers.Edit",
    "TransferDestinations.Create",
    "TransferDestinations.Edit",
    "TransferDestinations.Delete",
    "AgentGrouping.Create",
    "AgentGrouping.Edit",
    "AnalyticsConnectors.View",
    "ContactLensCustomVocabulary.Edit",
    "DeleteCallRecordings",
  ])

  security_profiles = {
    admin = {
      description = "Full administration of the contact centre."
      permissions = local.admin_permissions
    }
    manager = {
      description = "Team lead: metrics, recordings, user and routing changes. No flow editing."
      permissions = local.manager_permissions
    }
    agent = {
      description = "Takes calls and sees own metrics."
      permissions = local.agent_permissions
    }
    quality-analyst = {
      description = "Reviews recordings, transcripts and analytics. Read-only."
      permissions = local.quality_analyst_permissions
    }
  }

  sample_users = var.create_sample_users ? {
    admin           = { first = "Sample", last = "Admin", profile = "admin" }
    manager         = { first = "Sample", last = "Manager", profile = "manager" }
    agent           = { first = "Sample", last = "Agent", profile = "agent" }
    quality-analyst = { first = "Sample", last = "Analyst", profile = "quality-analyst" }
  } : {}
}

# -------------------------------------------------------------------- instance
resource "aws_connect_instance" "this" {
  instance_alias                   = var.name_prefix
  identity_management_type         = "CONNECT_MANAGED"
  inbound_calls_enabled            = true
  outbound_calls_enabled           = true
  contact_flow_logs_enabled        = true
  contact_lens_enabled             = true
  early_media_enabled              = true
  auto_resolve_best_voices_enabled = true
}

# --------------------------------------------------------------------- storage
module "storage_bucket" {
  source = "../s3_bucket"

  bucket_name   = "${var.name_prefix}-${local.account_id}-connect-storage"
  kms_key_arn   = var.kms_key_arn
  force_destroy = var.force_destroy
}

locals {
  s3_storage = {
    CALL_RECORDINGS   = "recordings"
    CHAT_TRANSCRIPTS  = "chat-transcripts"
    SCHEDULED_REPORTS = "reports"
  }
  kinesis_storage = {
    CONTACT_TRACE_RECORDS = var.ctr_stream_arn
    AGENT_EVENTS          = var.agent_events_stream_arn
  }
}

resource "aws_connect_instance_storage_config" "s3" {
  for_each      = local.s3_storage
  instance_id   = aws_connect_instance.this.id
  resource_type = each.key

  storage_config {
    storage_type = "S3"
    s3_config {
      bucket_name   = module.storage_bucket.bucket_id
      bucket_prefix = each.value
      encryption_config {
        encryption_type = "KMS"
        key_id          = var.kms_key_arn
      }
    }
  }
}

resource "aws_connect_instance_storage_config" "kinesis" {
  for_each      = local.kinesis_storage
  instance_id   = aws_connect_instance.this.id
  resource_type = each.key

  storage_config {
    storage_type = "KINESIS_STREAM"
    kinesis_stream_config {
      stream_arn = each.value
    }
  }
}

# --------------------------------------------------------------------- routing
resource "aws_connect_hours_of_operation" "business" {
  instance_id = aws_connect_instance.this.id
  name        = "${var.name_prefix}-business-hours"
  description = "Monday to Friday, ${var.opening_hour}:00 to ${var.closing_hour}:00."
  time_zone   = var.time_zone

  dynamic "config" {
    for_each = local.weekdays
    content {
      day = config.value
      start_time {
        hours   = var.opening_hour
        minutes = 0
      }
      end_time {
        hours   = var.closing_hour
        minutes = 0
      }
    }
  }
}

resource "aws_connect_quick_connect" "escalation" {
  instance_id = aws_connect_instance.this.id
  name        = "${var.name_prefix}-escalation-quick-connect"
  description = "Transfer to the escalation phone number."

  quick_connect_config {
    quick_connect_type = "PHONE_NUMBER"
    phone_config {
      phone_number = var.escalation_phone_number
    }
  }
}

resource "aws_connect_queue" "general" {
  instance_id           = aws_connect_instance.this.id
  name                  = "${var.name_prefix}-general-queue"
  description           = "General enquiries."
  hours_of_operation_id = aws_connect_hours_of_operation.business.hours_of_operation_id
}

resource "aws_connect_queue" "escalation" {
  instance_id           = aws_connect_instance.this.id
  name                  = "${var.name_prefix}-escalation-queue"
  description           = "Calls escalated from the AI agent."
  hours_of_operation_id = aws_connect_hours_of_operation.business.hours_of_operation_id
  quick_connect_ids     = [aws_connect_quick_connect.escalation.quick_connect_id]
}

resource "aws_connect_routing_profile" "agent" {
  instance_id               = aws_connect_instance.this.id
  name                      = "${var.name_prefix}-agent-routing-profile"
  description               = "Voice routing for agents."
  default_outbound_queue_id = aws_connect_queue.general.queue_id

  media_concurrencies {
    channel     = "VOICE"
    concurrency = 1
  }

  queue_configs {
    channel  = "VOICE"
    delay    = 0
    priority = 1
    queue_id = aws_connect_queue.general.queue_id
  }

  queue_configs {
    channel  = "VOICE"
    delay    = 0
    priority = 2
    queue_id = aws_connect_queue.escalation.queue_id
  }
}

# ------------------------------------------------------------- security + users
resource "aws_connect_security_profile" "this" {
  for_each    = local.security_profiles
  instance_id = aws_connect_instance.this.id
  name        = "${var.name_prefix}-${each.key}"
  description = each.value.description
  permissions = each.value.permissions
}

resource "random_password" "user" {
  for_each         = local.sample_users
  length           = 20
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
  special          = true
  override_special = "!#$%*+-=?"
}

resource "aws_connect_user" "sample" {
  for_each             = local.sample_users
  instance_id          = aws_connect_instance.this.id
  name                 = "${var.name_prefix}-${each.key}"
  password             = random_password.user[each.key].result
  routing_profile_id   = aws_connect_routing_profile.agent.routing_profile_id
  security_profile_ids = [aws_connect_security_profile.this[each.value.profile].security_profile_id]

  identity_info {
    first_name = each.value.first
    last_name  = each.value.last
    email      = replace(var.sample_user_email_pattern, "{user}", each.key)
  }

  phone_config {
    phone_type                    = "SOFT_PHONE"
    auto_accept                   = false
    after_contact_work_time_limit = 0
  }
}

# ---------------------------------------------------------------- phone number
resource "aws_connect_phone_number" "main" {
  target_arn   = aws_connect_instance.this.arn
  country_code = var.phone_country_code
  type         = "DID"
  description  = "Main inbound number for ${var.name_prefix}."
}
