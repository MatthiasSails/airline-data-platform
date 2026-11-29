terraform {
  required_version = ">= 1.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

# Same region as the cluster. Credentials come from the environment
# (AWS_PROFILE=eks -> credential_process -> macOS Keychain), never from a file here.
provider "aws" {
  region = "eu-central-1"
}
