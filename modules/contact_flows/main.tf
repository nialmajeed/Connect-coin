data "aws_region" "current" {}

locals {
  region = data.aws_region.current.name
}

# ----------------------------------------------- Lambda access from Connect
resource "aws_lambda_permission" "connect" {
  for_each = {
    announcement_reader = var.announcement_reader_function_name
    repeat_caller       = var.repeat_caller_function_name
  }

  statement_id   = "AllowConnectInvoke"
  action         = "lambda:InvokeFunction"
  function_name  = each.value
  principal      = "connect.amazonaws.com"
  source_arn     = var.instance_arn
  source_account = var.account_id
}

resource "aws_connect_lambda_function_association" "this" {
  for_each = {
    announcement_reader = var.announcement_reader_arn
    repeat_caller       = var.repeat_caller_arn
  }

  instance_id  = var.instance_id
  function_arn = each.value

  depends_on = [aws_lambda_permission.connect]
}

# ------------------------------------------------------------ Lex bot access
# The aws provider only associates Lex V1 bots, so Lex V2 aliases use the CLI.
resource "terraform_data" "lex_association" {
  for_each = {
    menu = var.menu_bot_alias_arn
    ai   = var.ai_bot_alias_arn
  }

  input = {
    instance_id = var.instance_id
    alias_arn   = each.value
    region      = local.region
  }

  provisioner "local-exec" {
    command = "aws connect associate-bot --region ${self.input.region} --instance-id ${self.input.instance_id} --lex-v2-bot AliasArn=${self.input.alias_arn}"
  }

  provisioner "local-exec" {
    when    = destroy
    command = "aws connect disassociate-bot --region ${self.input.region} --instance-id ${self.input.instance_id} --lex-v2-bot AliasArn=${self.input.alias_arn}"
  }
}

# --------------------------------------------------------------------- modules
resource "aws_connect_contact_flow_module" "announcement" {
  instance_id = var.instance_id
  name        = "${var.name_prefix}-announcement-module"
  description = "Plays the active announcement, if there is one."
  content = templatefile("${path.module}/flows/announcement-module.json.tftpl", {
    announcement_reader_arn = var.announcement_reader_arn
  })

  depends_on = [aws_connect_lambda_function_association.this]
}

resource "aws_connect_contact_flow_module" "repeat_caller" {
  instance_id = var.instance_id
  name        = "${var.name_prefix}-repeat-caller-module"
  description = "Counts calls per number and blocks repeat callers."
  content = templatefile("${path.module}/flows/repeat-caller-module.json.tftpl", {
    repeat_caller_arn = var.repeat_caller_arn
  })

  depends_on = [aws_connect_lambda_function_association.this]
}

# ------------------------------------------------------------------ main flow
resource "aws_connect_contact_flow" "main" {
  instance_id = var.instance_id
  name        = "${var.name_prefix}-main-flow"
  description = "Inbound flow: announcement, repeat caller check, hours, IVR, AI agent, escalation."
  type        = "CONTACT_FLOW"
  content = templatefile("${path.module}/flows/main-flow.json.tftpl", {
    announcement_module_id  = aws_connect_contact_flow_module.announcement.contact_flow_module_id
    repeat_caller_module_id = aws_connect_contact_flow_module.repeat_caller.contact_flow_module_id
    hours_of_operation_id   = var.hours_of_operation_id
    menu_bot_alias_arn      = var.menu_bot_alias_arn
    ai_bot_alias_arn        = var.ai_bot_alias_arn
    escalation_phone_number = var.escalation_phone_number
  })

  depends_on = [terraform_data.lex_association]
}

# The aws provider cannot attach a flow to a phone number, so use the CLI.
resource "terraform_data" "phone_number_flow" {
  input = {
    instance_id     = var.instance_id
    phone_number_id = var.phone_number_id
    flow_id         = aws_connect_contact_flow.main.contact_flow_id
    region          = local.region
  }

  triggers_replace = [aws_connect_contact_flow.main.contact_flow_id, var.phone_number_id]

  provisioner "local-exec" {
    command = "aws connect associate-phone-number-contact-flow --region ${self.input.region} --instance-id ${self.input.instance_id} --phone-number-id ${self.input.phone_number_id} --contact-flow-id ${self.input.flow_id}"
  }

  provisioner "local-exec" {
    when       = destroy
    on_failure = continue
    command    = "aws connect disassociate-phone-number-contact-flow --region ${self.input.region} --instance-id ${self.input.instance_id} --phone-number-id ${self.input.phone_number_id}"
  }
}
