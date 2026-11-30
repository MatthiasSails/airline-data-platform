# Pinned Terraform and provider versions.
terraform {
  required_version = ">= 1.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

# Credentials from the environment (AWS_PROFILE=terraform).
provider "aws" {
  region = "eu-central-1"
}
