locals {
  warden_role = "model-user"
}

# ---------------------------------------------------------------------------
# 1. Warden signs assertions that AWS can check
# ---------------------------------------------------------------------------

resource "warden_oidc_issuer" "this" {
  issuer_url = "https://${local.issuer_host}"
}

# ---------------------------------------------------------------------------
# 2. Who the agent is
# ---------------------------------------------------------------------------

# Agents sign in with a JWT. agent-jwt.sh stands in for the platform that
# would issue it, such as Kubernetes or GitHub Actions.
resource "warden_auth_jwt" "agents" {
  path                   = "agents"
  jwt_validation_pubkeys = [file("${path.module}/agent.pub.pem")]
  bound_issuer           = "https://agents.example.com"
  bound_audiences        = ["warden"]
}

# The agent of record. dev-admins, the group you signed in with on the dev
# server, answers for it.
resource "warden_entity" "agent" {
  name        = "coding-agent"
  description = "Writes code with Claude Code, and asks Amazon Nova for help."
  aliases     = [{ mount = warden_auth_jwt.agents.mount_path, name = "coding-agent" }]
  sponsor     = { group = "dev-admins" }
}

# ---------------------------------------------------------------------------
# 3. The AWS credential, with no AWS key
# ---------------------------------------------------------------------------

resource "warden_credential_source" "aws" {
  name = "aws"
  type = "aws"
  config = {
    auth_method = "oidc_federation"
    region      = var.region
  }
  depends_on = [warden_oidc_issuer.this]
}

resource "warden_credential_spec" "bedrock" {
  name    = "bedrock"
  source  = warden_credential_source.aws.name
  max_ttl = "1h"
  config = {
    mint_method          = "sts_assume_role"
    role_arn             = aws_iam_role.bedrock.arn
    subject_token_source = "warden_entity"
  }
}

# ---------------------------------------------------------------------------
# 4. What the agent may do
# ---------------------------------------------------------------------------

# A mount for the models alone. A model call that isn't streamed answers only
# when the model is done, so the timeout is long.
resource "warden_provider_mount" "bedrock" {
  path        = "bedrock"
  type        = "aws"
  description = "Amazon Bedrock models."
  config = {
    auto_auth_path = warden_auth_jwt.agents.mount_path
    timeout        = "300s"
    max_body_size  = "20971520"
  }
}

# Bedrock puts the model in the path, /model/<model ID>/..., so Warden picks
# models by path: Claude Sonnet and Haiku, and the Amazon Nova family. Which
# Nova models is the IAM role's to say.
resource "warden_policy" "models" {
  name   = "bedrock-models"
  policy = <<-EOT
    path "bedrock/gateway/model/us.anthropic.claude-sonnet-*" {
      capabilities = ["create", "update"]
    }

    path "bedrock/gateway/model/us.anthropic.claude-haiku-*" {
      capabilities = ["create", "update"]
    }

    path "bedrock/gateway/model/us.amazon.nova-*" {
      capabilities = ["create", "update"]
    }

    # Claude Code lists the inference profiles when it starts.
    path "bedrock/gateway/inference-profiles*" {
      capabilities = ["read"]
    }
  EOT
}

resource "warden_role" "model_user" {
  name           = local.warden_role
  description    = "Calls Claude Sonnet and Haiku, and Amazon Nova, on Amazon Bedrock."
  policies       = [warden_policy.models.name]
  cred_spec_name = warden_credential_spec.bedrock.name
  provider_path  = warden_provider_mount.bedrock.mount_path
}

resource "warden_group" "model_users" {
  name    = "model-users"
  type    = "static"
  roles   = [warden_role.model_user.name]
  members = [{ entity = warden_entity.agent.name }]
}

# ---------------------------------------------------------------------------
# 5. A record of every call
# ---------------------------------------------------------------------------

resource "warden_audit_device" "log" {
  path = "audit-log"
  type = "file"
  config = {
    file_path    = abspath("${path.module}/audit.log")
    flush_period = "1s"
  }
}
