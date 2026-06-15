data "archive_file" "start_export" {
  type        = "zip"
  source_file = "${path.module}/../scripts/start_export.py"
  output_path = "${path.module}/.terraform/build/start_export.zip"
}

data "archive_file" "check_export" {
  type        = "zip"
  source_file = "${path.module}/../scripts/check_export.py"
  output_path = "${path.module}/.terraform/build/check_export.zip"
}

resource "aws_cloudwatch_log_group" "start_export" {
  name              = "/aws/lambda/${local.name_prefix}-start-export"
  retention_in_days = var.cloudwatch_log_retention_days
}

resource "aws_cloudwatch_log_group" "check_export" {
  name              = "/aws/lambda/${local.name_prefix}-check-export"
  retention_in_days = var.cloudwatch_log_retention_days
}

resource "aws_lambda_function" "start_export" {
  function_name = "${local.name_prefix}-start-export"
  role          = aws_iam_role.lambda_export.arn
  handler       = "start_export.handler"
  runtime       = "python3.12"
  timeout       = 300
  memory_size   = 256

  filename         = data.archive_file.start_export.output_path
  source_code_hash = data.archive_file.start_export.output_base64sha256

  environment {
    variables = {
      LOG_LEVEL              = "INFO"
      EXPORT_FORMAT          = var.export_format
      DEFAULT_S3_BUCKET      = var.analytics_bucket_name
      DEFAULT_RAW_PREFIX     = local.raw_prefix
      DEFAULT_CURATED_PREFIX = local.curated_prefix
    }
  }

  depends_on = [
    aws_cloudwatch_log_group.start_export,
    aws_iam_role_policy.lambda_export,
  ]

  tags = {
    Name = "${local.name_prefix}-start-export"
  }
}

resource "aws_lambda_function" "check_export" {
  function_name = "${local.name_prefix}-check-export"
  role          = aws_iam_role.lambda_export.arn
  handler       = "check_export.handler"
  runtime       = "python3.12"
  timeout       = 60
  memory_size   = 256

  filename         = data.archive_file.check_export.output_path
  source_code_hash = data.archive_file.check_export.output_base64sha256

  environment {
    variables = {
      LOG_LEVEL = "INFO"
    }
  }

  depends_on = [
    aws_cloudwatch_log_group.check_export,
    aws_iam_role_policy.lambda_export,
  ]

  tags = {
    Name = "${local.name_prefix}-check-export"
  }
}
