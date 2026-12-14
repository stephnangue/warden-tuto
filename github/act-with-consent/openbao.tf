# OpenBao keeps each person's GitHub grant, and gives Warden a token of that
# person only. Warden holds no OpenBao credential: it signs a statement naming
# the person and the agent, and OpenBao checks it with Warden's public keys.
# OpenBao speaks Vault's API, so the vault_* resources of the hashicorp/vault
# provider set it up.

# Warden signs as itself, on your machine.
resource "warden_oidc_issuer" "this" {
  issuer_url = var.warden_address
}

# OpenBao runs in a container: it fetches Warden's keys through the host, but
# expects the issuer Warden names itself with.
resource "vault_jwt_auth_backend" "warden" {
  path         = "jwt"
  jwks_url     = "${replace(var.warden_address, "127.0.0.1", "host.docker.internal")}/oidc/jwks"
  bound_issuer = var.warden_address
  depends_on   = [warden_oidc_issuer.this]
}

# ---------------------------------------------------------------------------
# 1. The grants: the OAuth app engine
# ---------------------------------------------------------------------------

# The engine keeps each person's refresh token, under their name, and gives an
# access token of theirs to whoever may read that name. put-github-app.sh tells
# it which GitHub App the grants are for; enroll.py adds a person's grant.
resource "vault_mount" "github" {
  path        = "github"
  type        = "oauthapp"
  description = "GitHub grants, one per person, from their consent."
}

# ---------------------------------------------------------------------------
# 2. Who may read which grant
# ---------------------------------------------------------------------------

# Warden signs for the person, with the agent in act. The subject is the person's
# ID, as their identity provider gave it: OpenBao names the login after it, and
# this policy lets it read that person's grant, and no other.
resource "vault_policy" "person" {
  name   = "github-person"
  policy = <<-EOT
    path "${vault_mount.github.path}/creds/{{identity.entity.aliases.${vault_jwt_auth_backend.warden.accessor}.name}}" {
      capabilities = ["read"]
    }
  EOT
}

# A person's ID is unique within one Warden namespace only, so the role binds
# the namespace too.
resource "vault_jwt_auth_backend_role" "person" {
  backend         = vault_jwt_auth_backend.warden.path
  role_name       = "github-person"
  role_type       = "jwt"
  user_claim      = "sub"
  bound_claims    = { warden_namespace = "root" }
  bound_audiences = [var.openbao_audience]
  token_policies  = [vault_policy.person.name]
  token_ttl       = 300
}
