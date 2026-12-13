terraform {
  required_version = ">= 1.11"
  required_providers {
    gitlab = {
      source  = "gitlabhq/gitlab"
      version = "~> 19.6"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    vault = {
      source  = "hashicorp/vault"
      version = "~> 5.0"
    }
    warden = {
      source = "wardengateway/warden"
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

# The dev-mode OpenBao of docker-compose.yml, which speaks Vault's API.
provider "vault" {
  address = var.openbao_address
  token   = var.openbao_token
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

# Where GitLab sends a person back after they sign in.
variable "oauth_redirect_url" {
  type    = string
  default = "http://localhost:8251/oidc/callback"
}

# Root's other token, secrets/warden.token:
#   export TF_VAR_gitlab_admin_token=$(cat secrets/warden.token)
variable "gitlab_admin_token" {
  type      = string
  sensitive = true
  ephemeral = true
}

variable "openbao_address" {
  type    = string
  default = "http://127.0.0.1:8200"
}

# The audience of what Warden signs for OpenBao.
variable "openbao_audience" {
  type    = string
  default = "openbao"
}

variable "openbao_token" {
  type      = string
  sensitive = true
  default   = "root"
}

variable "rotation_period" {
  type    = string
  default = "168h"
}
