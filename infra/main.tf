terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

variable "aws_region" {
  description = "AWS region to deploy into."
  type        = string
  default     = "ap-south-1"
}

variable "app_name" {
  description = "Base name for ECR repo, Lambda function, and IAM role."
  type        = string
  default     = "resume-api"
}

variable "github_repo" {
  description = "GitHub repo allowed to assume the deploy role, as OWNER/REPO."
  type        = string
  # e.g. "adhithya/resume-api" -- edit in terraform.tfvars before apply.
}

variable "create_oidc_provider" {
  description = "Create the GitHub Actions OIDC provider. Set false if your AWS account already has one."
  type        = bool
  default     = true
}

data "aws_caller_identity" "current" {}
