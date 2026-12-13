terraform {
  required_version = ">= 1.11"

  required_providers {
    vault = {
      source  = "hashicorp/vault"
      version = "~> 5.0"
    }
    warden = {
      source  = "wardengateway/warden"
      version = "~> 0.1"
    }
  }
}

# The dev-mode OpenBao of docker-compose.yml, which speaks Vault's API. Only
# Terraform uses this token: Warden and the agents never see it.
provider "vault" {
  address = var.openbao_address
  token   = var.openbao_token
}

# The session `warden login` saved.
provider "warden" {
  address = var.warden_address
}
