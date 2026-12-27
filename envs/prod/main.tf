terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }

  # Configure with: terraform init -backend-config=backend.hcl (see backend.hcl.example)
  backend "s3" {}
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project     = "coin-contact-centre"
      Environment = "prod"
      Owner       = var.owner
      ManagedBy   = "terraform"
      CostCentre  = var.cost_centre
    }
  }
}

module "contact_centre" {
  source = "../../modules/contact_centre"

  org                     = var.org
  environment             = "prod"
  escalation_phone_number = var.escalation_phone_number
  create_sample_users     = false
  force_destroy           = false
  deletion_protection     = true
  log_retention_days      = var.log_retention_days
  enable_api_access_logs  = var.enable_api_access_logs

  repeat_caller_window_seconds = var.repeat_caller_window_seconds
  repeat_caller_max_calls      = var.repeat_caller_max_calls
  repeat_caller_block_seconds  = var.repeat_caller_block_seconds

  lake_formation_admin_arns = var.lake_formation_admin_arns
  share_with_account_id     = var.share_with_account_id
  quicksight_principal_arn  = var.quicksight_principal_arn
}
