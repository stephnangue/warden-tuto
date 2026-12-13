locals {
  name        = "warden-bedrock-${random_id.suffix.hex}"
  issuer_host = aws_s3_bucket.issuer.bucket_regional_domain_name

  # The two public documents AWS reads to check what Warden signs. Warden
  # serves them at the same paths.
  issuer_documents = toset([".well-known/openid-configuration", "oidc/jwks"])

  # The models the IAM role may call, by model ID. The agent reaches each one
  # through its US inference profile, us.<model ID>, which runs it in one of
  # several US regions.
  models = [
    "anthropic.claude-sonnet-4-6",
    "anthropic.claude-haiku-4-5-20251001-v1:0",
    "amazon.nova-micro-v1:0",
    "amazon.nova-lite-v1:0",
  ]
}

resource "random_id" "suffix" {
  byte_length = 4
}

data "aws_caller_identity" "current" {}

# ---------------------------------------------------------------------------
# 1. Warden's public keys, where AWS can read them
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "issuer" {
  bucket        = "${local.name}-issuer"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "issuer" {
  bucket                  = aws_s3_bucket.issuer.id
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = false
  restrict_public_buckets = false
}

# Anyone may read the two documents, and nothing else.
data "aws_iam_policy_document" "issuer" {
  statement {
    actions   = ["s3:GetObject"]
    resources = [for document in local.issuer_documents : "${aws_s3_bucket.issuer.arn}/${document}"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }
  }
}

resource "aws_s3_bucket_policy" "issuer" {
  bucket     = aws_s3_bucket.issuer.id
  policy     = data.aws_iam_policy_document.issuer.json
  depends_on = [aws_s3_bucket_public_access_block.issuer]
}

data "http" "issuer" {
  for_each   = local.issuer_documents
  url        = "${var.warden_address}/${each.key}"
  depends_on = [warden_oidc_issuer.this]

  lifecycle {
    postcondition {
      condition     = self.status_code == 200
      error_message = "Warden answered ${self.status_code} for /${each.key}."
    }
  }
}

resource "aws_s3_object" "issuer" {
  for_each      = local.issuer_documents
  bucket        = aws_s3_bucket.issuer.id
  key           = each.key
  content       = data.http.issuer[each.key].response_body
  content_type  = "application/json"
  cache_control = "max-age=60"
}

# ---------------------------------------------------------------------------
# 2. AWS trusts Warden, for one agent in one role
# ---------------------------------------------------------------------------

resource "aws_iam_openid_connect_provider" "warden" {
  url            = "https://${local.issuer_host}"
  client_id_list = ["sts.amazonaws.com"]
  depends_on     = [aws_s3_object.issuer, aws_s3_bucket_policy.issuer]
}

data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity", "sts:TagSession"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.warden.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.issuer_host}:aud"
      values   = ["sts.amazonaws.com"]
    }

    # The agent: the entity registered in warden.tf, and no other.
    condition {
      test     = "StringEquals"
      variable = "${local.issuer_host}:sub"
      values   = ["wfe:root:${warden_entity.agent.id}"]
    }

    # The Warden role it acts under.
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/warden_role"
      values   = ["root/${local.warden_role}"]
    }
  }
}

# The name holds the start of the agent's ID. A restarted dev server gives the
# agent a new ID, so Terraform creates a new role, which AWS accepts in
# seconds: a changed trust policy can take minutes.
resource "aws_iam_role" "bedrock" {
  name               = "${local.name}-${substr(warden_entity.agent.id, 0, 8)}"
  assume_role_policy = data.aws_iam_policy_document.trust.json
}

# ---------------------------------------------------------------------------
# 3. Which models
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "bedrock" {
  # The four models, through their inference profiles. A profile needs both:
  # the profile in the region the agent calls, and the model in every region
  # the profile may send the call to.
  statement {
    actions = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
    resources = concat(
      [for model in local.models : "arn:aws:bedrock:${var.region}:${data.aws_caller_identity.current.account_id}:inference-profile/us.${model}"],
      [for model in local.models : "arn:aws:bedrock:*::foundation-model/${model}"],
    )
  }

  # Claude Code lists the inference profiles when it starts.
  statement {
    actions   = ["bedrock:ListInferenceProfiles", "bedrock:GetInferenceProfile"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "bedrock" {
  name   = "invoke-models"
  role   = aws_iam_role.bedrock.id
  policy = data.aws_iam_policy_document.bedrock.json
}
