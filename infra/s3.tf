resource "aws_s3_bucket" "analytics" {
  bucket        = var.analytics_bucket_name
  force_destroy = var.analytics_bucket_force_destroy
}

# DynamoDB export writes directly to S3 using the dynamodb.amazonaws.com service
# principal. The caller (Lambda) also needs matching S3 IAM permissions.
data "aws_iam_policy_document" "dynamodb_export" {
  statement {
    sid    = "AllowDynamoDBExportListBucket"
    effect = "Allow"

    principals {
      type        = "Service"
      identifiers = ["dynamodb.amazonaws.com"]
    }

    actions = ["s3:ListBucket"]

    resources = [aws_s3_bucket.analytics.arn]

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["${local.raw_prefix}/*"]
    }
  }

  statement {
    sid    = "AllowDynamoDBExportToRawPrefix"
    effect = "Allow"

    principals {
      type        = "Service"
      identifiers = ["dynamodb.amazonaws.com"]
    }

    actions = [
      "s3:PutObject",
      "s3:PutObjectAcl",
      "s3:AbortMultipartUpload",
    ]

    resources = ["${aws_s3_bucket.analytics.arn}/${local.raw_prefix}/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values = [
        "arn:aws:dynamodb:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:table/*",
      ]
    }
  }
}

resource "aws_s3_bucket_policy" "dynamodb_export" {
  bucket = aws_s3_bucket.analytics.id
  policy = data.aws_iam_policy_document.dynamodb_export.json
}

resource "aws_s3_bucket_public_access_block" "analytics" {
  bucket = aws_s3_bucket.analytics.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Production deployments may prefer SSE-KMS with a customer-managed KMS key for
# finer-grained access control and auditability.
resource "aws_s3_bucket_server_side_encryption_configuration" "analytics" {
  bucket = aws_s3_bucket.analytics.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "analytics" {
  bucket = aws_s3_bucket.analytics.id

  versioning_configuration {
    status = var.enable_analytics_bucket_versioning ? "Enabled" : "Disabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "analytics" {
  bucket = aws_s3_bucket.analytics.id

  rule {
    id     = "expire-raw-exports"
    status = "Enabled"

    filter {
      prefix = "${local.raw_prefix}/"
    }

    expiration {
      days = var.raw_export_retention_days
    }

    dynamic "noncurrent_version_expiration" {
      for_each = var.enable_analytics_bucket_versioning ? [1] : []
      content {
        noncurrent_days = var.raw_export_retention_days
      }
    }
  }

  rule {
    id     = "expire-athena-results"
    status = "Enabled"

    filter {
      prefix = "${local.athena_results_prefix}/"
    }

    expiration {
      days = var.athena_results_retention_days
    }

    dynamic "noncurrent_version_expiration" {
      for_each = var.enable_analytics_bucket_versioning ? [1] : []
      content {
        noncurrent_days = var.athena_results_retention_days
      }
    }
  }

  rule {
    id     = "expire-glue-temp"
    status = "Enabled"

    filter {
      prefix = "${local.glue_temp_prefix}/"
    }

    expiration {
      days = 7
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }

    dynamic "noncurrent_version_expiration" {
      for_each = var.enable_analytics_bucket_versioning ? [1] : []
      content {
        noncurrent_days = 7
      }
    }
  }

  dynamic "rule" {
    for_each = var.enable_analytics_bucket_versioning ? [1] : []
    content {
      id     = "expire-noncurrent-versions-global"
      status = "Enabled"

      filter {}

      noncurrent_version_expiration {
        noncurrent_days = 1
      }

      expiration {
        expired_object_delete_marker = true
      }
    }
  }
}

resource "aws_s3_object" "glue_etl_script" {
  bucket = aws_s3_bucket.analytics.id
  key    = local.glue_script_s3_key
  source = "${path.module}/../scripts/dynamodb_to_parquet.py"
  etag   = filemd5("${path.module}/../scripts/dynamodb_to_parquet.py")

  tags = {
    Name = "${local.name_prefix}-glue-etl-script"
  }
}
