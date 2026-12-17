terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

variable "aws_region" {
  description = "AWS region for EU data residency"
  type        = string
  default     = "eu-central-1"
}

variable "project_name" {
  description = "Project prefix for resource naming and FinOps tagging"
  type        = string
  default     = "order-audit-api"
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project    = var.project_name
      ManagedBy  = "Terraform"
      Compliance = "EU-GDPR"
    }
  }
}