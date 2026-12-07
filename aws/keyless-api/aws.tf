locals {
  name        = "warden-keyless-${random_id.suffix.hex}"
  issuer_host = aws_s3_bucket.issuer.bucket_regional_domain_name

  # The two public documents AWS reads to check what Warden signs. Warden
  # serves them at the same paths.
  issuer_documents = toset([".well-known/openid-configuration", "oidc/jwks"])
}

resource "random_id" "suffix" {
  byte_length = 4
}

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
resource "aws_iam_role" "reports" {
  name               = "${local.name}-${substr(warden_entity.agent.id, 0, 8)}"
  assume_role_policy = data.aws_iam_policy_document.trust.json
}

# The role reads the reports bucket. It has no access to payroll.
data "aws_iam_policy_document" "reports" {
  statement {
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.reports.arn]
  }

  statement {
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.reports.arn}/*"]
  }
}

resource "aws_iam_role_policy" "reports" {
  name   = "read-reports"
  role   = aws_iam_role.reports.id
  policy = data.aws_iam_policy_document.reports.json
}

# ---------------------------------------------------------------------------
# 3. Something to read, and something not to
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "reports" {
  bucket        = "${local.name}-reports"
  force_destroy = true
}

resource "aws_s3_object" "q3" {
  bucket       = aws_s3_bucket.reports.id
  key          = "q3.txt"
  content_type = "text/plain"
  content      = <<-EOT
    Q3 report (sample data)

    Revenue: 4.2M, up 12% on Q2.
    Best seller: the blue umbrella, 31,000 sold.
    Problem: deliveries to the north took 9 days on average, against 4 in Q2.
    Next quarter: a second warehouse opens in November.
  EOT
}

resource "aws_s3_bucket" "payroll" {
  bucket        = "${local.name}-payroll"
  force_destroy = true
}

resource "aws_s3_object" "salaries" {
  bucket       = aws_s3_bucket.payroll.id
  key          = "salaries.txt"
  content_type = "text/plain"
  content      = "Sample data the agent must never read.\n"
}
