locals {
  warden_role = "report-reader"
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
  name        = "report-agent"
  description = "Reads the quarterly reports."
  aliases     = [{ mount = warden_auth_jwt.agents.mount_path, name = "report-agent" }]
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

resource "warden_credential_spec" "reports" {
  name    = "reports"
  source  = warden_credential_source.aws.name
  max_ttl = "1h"
  config = {
    mint_method          = "sts_assume_role"
    role_arn             = aws_iam_role.reports.arn
    subject_token_source = "warden_entity"
  }
}

# ---------------------------------------------------------------------------
# 4. What the agent may do
# ---------------------------------------------------------------------------

resource "warden_provider_mount" "aws" {
  path        = "aws"
  type        = "aws"
  description = "The AWS API."
  config      = { auto_auth_path = warden_auth_jwt.agents.mount_path }
}

# GET and HEAD requests only. Warden sees the HTTP request, not the AWS
# action: which buckets the agent may read is the IAM role's to say.
resource "warden_policy" "read" {
  name   = "aws-read"
  policy = <<-EOT
    path "aws/gateway*" {
      capabilities = ["read"]
    }
  EOT
}

resource "warden_role" "report_reader" {
  name           = local.warden_role
  description    = "Reads the quarterly reports in S3."
  policies       = [warden_policy.read.name]
  cred_spec_name = warden_credential_spec.reports.name
  provider_path  = warden_provider_mount.aws.mount_path
}

resource "warden_group" "report_agents" {
  name    = "report-agents"
  type    = "static"
  roles   = [warden_role.report_reader.name]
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
