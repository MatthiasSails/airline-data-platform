terraform {
  required_version = ">= 1.5"

  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.0"
    }
  }
}

# The API token comes from the environment (CLOUDFLARE_API_TOKEN), filled from the
# macOS Keychain at run time -- never from a file in this directory.
provider "cloudflare" {}
