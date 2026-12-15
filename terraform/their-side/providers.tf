terraform {
  required_version = ">= 1.11"

  # Local state: built before the lab run and destroyed after it.

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region              = var.same_region
  profile             = var.aws_profile
  allowed_account_ids = [var.allowed_account_id]

  default_tags {
    tags = {
      Project   = var.name
      ManagedBy = "terraform"
    }
  }
}

provider "aws" {
  alias               = "other_region"
  region              = var.other_region
  profile             = var.aws_profile
  allowed_account_ids = [var.allowed_account_id]

  default_tags {
    tags = {
      Project   = var.name
      ManagedBy = "terraform"
    }
  }
}
