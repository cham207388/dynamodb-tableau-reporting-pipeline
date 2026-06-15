resource "aws_glue_catalog_database" "analytics" {
  name        = var.glue_database_name
  description = "Curated reporting tables for DynamoDB exports consumed by Athena and Tableau"
}

resource "aws_glue_job" "dynamodb_to_parquet" {
  name     = "${local.name_prefix}-${var.glue_job_name}"
  role_arn = aws_iam_role.glue.arn

  glue_version      = var.glue_version
  worker_type       = var.glue_worker_type
  number_of_workers = var.glue_number_of_workers
  timeout           = 120
  max_retries       = 1

  command {
    name            = "glueetl"
    script_location = "s3://${aws_s3_bucket.analytics.id}/${local.glue_script_s3_key}"
    python_version  = "3"
  }

  default_arguments = {
    "--job-language"                     = "python"
    "--enable-metrics"                   = "true"
    "--enable-continuous-cloudwatch-log" = "true"
    "--continuous-log-logGroup"          = aws_cloudwatch_log_group.glue_job.name
    "--continuous-log-logStreamPrefix"   = local.name_prefix
    "--TempDir"                          = "s3://${aws_s3_bucket.analytics.id}/${local.glue_temp_prefix}/"
    "--GLUE_DATABASE_NAME"               = aws_glue_catalog_database.analytics.name
  }

  execution_property {
    max_concurrent_runs = 6
  }

  depends_on = [
    aws_s3_object.glue_etl_script,
    aws_iam_role_policy.glue_s3_catalog,
    aws_cloudwatch_log_group.glue_job,
  ]

  tags = {
    Name = "${local.name_prefix}-${var.glue_job_name}"
  }
}

# One crawler per reporting table keeps Athena table names aligned with logical_name.
resource "aws_glue_crawler" "curated" {
  for_each = var.enable_glue_crawler ? { for t in local.reporting_tables : t.logical_name => t } : {}

  name          = "${local.name_prefix}-crawler-${each.key}"
  role          = aws_iam_role.glue.arn
  database_name = aws_glue_catalog_database.analytics.name

  s3_target {
    path = "s3://${aws_s3_bucket.analytics.id}/${each.value.curated_prefix}/"
  }

  schema_change_policy {
    delete_behavior = "LOG"
    update_behavior = "UPDATE_IN_DATABASE"
  }

  configuration = jsonencode({
    Version = 1.0
    Grouping = {
      TableGroupingPolicy = "CombineCompatibleSchemas"
    }
    CrawlerOutput = {
      Partitions = {
        AddOrUpdateBehavior = "InheritFromTable"
      }
    }
  })

  tags = {
    Name        = "${local.name_prefix}-crawler-${each.key}"
    LogicalName = each.key
  }
}

resource "aws_iam_role_policy" "glue_crawler" {
  count = var.enable_glue_crawler ? 1 : 0
  name  = "${local.name_prefix}-glue-crawler"
  role  = aws_iam_role.glue.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "GlueCrawlerCatalog"
        Effect = "Allow"
        Action = [
          "glue:GetDatabase",
          "glue:GetTable",
          "glue:CreateTable",
          "glue:UpdateTable",
          "glue:GetPartitions",
          "glue:CreatePartition",
          "glue:BatchCreatePartition",
          "glue:UpdatePartition"
        ]
        Resource = [
          "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:catalog",
          "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:database/${aws_glue_catalog_database.analytics.name}",
          "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:table/${aws_glue_catalog_database.analytics.name}/*"
        ]
      }
    ]
  })
}
