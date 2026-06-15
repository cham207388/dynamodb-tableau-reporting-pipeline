resource "aws_iam_role" "step_functions" {
  name = "${local.name_prefix}-step-functions"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "states.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy" "step_functions" {
  name = "${local.name_prefix}-step-functions"
  role = aws_iam_role.step_functions.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      [
        {
          Sid    = "InvokeExportLambdas"
          Effect = "Allow"
          Action = "lambda:InvokeFunction"
          Resource = [
            aws_lambda_function.start_export.arn,
            aws_lambda_function.check_export.arn
          ]
        },
        {
          Sid    = "GlueJobOperations"
          Effect = "Allow"
          Action = [
            "glue:StartJobRun",
            "glue:GetJobRun",
            "glue:GetJobRuns",
            "glue:BatchStopJobRun"
          ]
          Resource = [
            "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:job/${aws_glue_job.dynamodb_to_parquet.name}"
          ]
        },
        {
          Sid    = "GlueServiceAccess"
          Effect = "Allow"
          Action = [
            "glue:GetJob"
          ]
          Resource = "*"
        },
        {
          Sid    = "CloudWatchLogsDelivery"
          Effect = "Allow"
          Action = [
            "logs:CreateLogDelivery",
            "logs:GetLogDelivery",
            "logs:UpdateLogDelivery",
            "logs:DeleteLogDelivery",
            "logs:ListLogDeliveries",
            "logs:PutResourcePolicy",
            "logs:DescribeResourcePolicies",
            "logs:DescribeLogGroups"
          ]
          Resource = "*"
        },
        {
          Sid    = "CloudWatchLogsWrite"
          Effect = "Allow"
          Action = [
            "logs:CreateLogStream",
            "logs:PutLogEvents"
          ]
          Resource = "${aws_cloudwatch_log_group.step_functions.arn}:*"
        }
      ],
      var.enable_glue_crawler ? [
        {
          Sid    = "GlueCrawlerOperations"
          Effect = "Allow"
          Action = [
            "glue:StartCrawler",
            "glue:GetCrawler",
            "glue:GetCrawlerMetrics"
          ]
          Resource = [
            for crawler in aws_glue_crawler.curated :
            "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:crawler/${crawler.name}"
          ]
        }
      ] : []
    )
  })
}
