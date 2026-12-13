terraform {
  required_version = ">= 1.11"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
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

# Your own AWS session. Only Terraform uses it: Warden and the agent never
# see it.
provider "aws" {
  region = var.region
}

# The session `warden login` saved.
provider "warden" {
  address = var.warden_address
}
