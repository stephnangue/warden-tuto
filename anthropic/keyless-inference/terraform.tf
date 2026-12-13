terraform {
  required_version = ">= 1.11"

  required_providers {
    anthropic = {
      source  = "anthropics/anthropic"
      version = "~> 0.1"
    }
    http = {
      source  = "hashicorp/http"
      version = "~> 3.4"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    warden = {
      source  = "wardengateway/warden"
      version = "~> 0.1"
    }
  }
}

# Your own Anthropic session, from `ant auth login --profile admin`. Only
# Terraform uses it: Warden and the agent never see it.
provider "anthropic" {
  organization_id = var.anthropic_organization_id
  profile         = var.anthropic_profile
}

# The session `warden login` saved.
provider "warden" {
  address = var.warden_address
}
