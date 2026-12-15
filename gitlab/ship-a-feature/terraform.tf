terraform {
  required_version = ">= 1.11"
  required_providers {
    gitlab = {
      source  = "gitlabhq/gitlab"
      version = "~> 19.6"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
    warden = {
      source  = "wardengateway/warden"
      version = "~> 0.1"
    }
  }
}

# Root, with the token GitLab wrote when it started (bootstrap.rb).
provider "gitlab" {
  base_url    = var.gitlab_url
  token       = trimspace(file("${path.module}/secrets/terraform.token"))
  cacert_file = var.gitlab_ca_file
}

# The session `warden login` saved.
provider "warden" {
  address = var.warden_address
}

variable "warden_address" {
  type    = string
  default = "http://127.0.0.1:8600"
}

variable "gitlab_url" {
  type    = string
  default = "https://localhost:8929"
}

variable "gitlab_ca_file" {
  type    = string
  default = "ca/ca.pem"
}

variable "rotation_period" {
  type    = string
  default = "168h"
}
