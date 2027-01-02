# ---------------------------------------------------------------------------
# Workload data bucket.
#
# Holds everything the pipeline touches:
#   artifacts/glue/attendance.zip          zipped Glue job scripts (published by CI)
#   attendance/raw/dt=YYYY-MM-DD/         input CSVs written by the ingestion Lambda
#   attendance/processed/                  Glue job output consumed by the catalog table
#
# The bucket itself is created out-of-band in each environment and imported
# into Terraform state (documented in the module README notes); every setting
# below is owned by Terraform from then on.
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "data" {
  bucket = var.data_bucket_name

  # force_destroy allows TF destroy to empty the bucket even when versioning
  # is enabled, avoiding manual cleanup of null-versioned delete markers.
  force_destroy = true

  tags = {
    Name = var.data_bucket_name
  }
}

resource "aws_s3_bucket_ownership_controls" "data" {
  bucket = aws_s3_bucket.data.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "data" {
  bucket = aws_s3_bucket.data.id

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "data" {
  bucket = aws_s3_bucket.data.id

  versioning_configuration {
    status = var.versioning_enabled ? "Enabled" : "Suspended"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "data" {
  bucket = aws_s3_bucket.data.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
    bucket_key_enabled = true
  }
}

# Deny any request that is not made over TLS.
data "aws_iam_policy_document" "deny_insecure_transport" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]

    resources = [
      aws_s3_bucket.data.arn,
      "${aws_s3_bucket.data.arn}/*",
    ]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "deny_insecure_transport" {
  bucket = aws_s3_bucket.data.id

  policy = data.aws_iam_policy_document.deny_insecure_transport.json

  depends_on = [aws_s3_bucket_public_access_block.data]
}
