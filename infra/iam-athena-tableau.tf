locals {
  athena_data_catalog_name = "AwsDataCatalog"
  athena_data_catalog_arn  = "arn:aws:athena:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:datacatalog/${local.athena_data_catalog_name}"
  athena_database_arn      = "${local.athena_data_catalog_arn}/database/${aws_glue_catalog_database.analytics.name}"
  athena_tables_arn        = "${local.athena_database_arn}/table/*"
}

resource "aws_iam_policy" "tableau_athena" {
  name        = "${local.name_prefix}-tableau-athena"
  description = "Least-privilege Athena and Glue read access for Tableau reporting. No write access to raw or curated data."

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AthenaQueryAccess"
        Effect = "Allow"
        Action = [
          "athena:StartQueryExecution",
          "athena:GetQueryExecution",
          "athena:GetQueryResults",
          "athena:GetQueryResultsStream",
          "athena:StopQueryExecution",
          "athena:GetWorkGroup"
        ]
        Resource = [
          "arn:aws:athena:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:workgroup/${aws_athena_workgroup.reporting.name}"
        ]
      },
      {
        Sid    = "AthenaListWorkGroups"
        Effect = "Allow"
        Action = [
          "athena:ListWorkGroups"
        ]
        Resource = "*"
      },
      {
        Sid    = "AthenaListGlobals"
        Effect = "Allow"
        Action = [
          "athena:ListDataCatalogs",
          "athena:ListDatabases",
          "athena:ListTableMetadata"
        ]
        Resource = "*"
      },
      {
        Sid    = "AthenaCatalogRead"
        Effect = "Allow"
        Action = [
          "athena:GetDataCatalog",
          "athena:GetDatabase",
          "athena:GetTableMetadata"
        ]
        Resource = [
          local.athena_data_catalog_arn,
          local.athena_database_arn,
          local.athena_tables_arn
        ]
      },
      {
        Sid    = "GlueReadCatalog"
        Effect = "Allow"
        Action = [
          "glue:GetDatabase",
          "glue:GetDatabases",
          "glue:GetTable",
          "glue:GetTables",
          "glue:GetPartition",
          "glue:GetPartitions",
          "glue:BatchGetPartition"
        ]
        Resource = [
          "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:catalog",
          "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:database/${aws_glue_catalog_database.analytics.name}",
          "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:table/${aws_glue_catalog_database.analytics.name}/*"
        ]
      },
      {
        Sid    = "S3BucketLocation"
        Effect = "Allow"
        Action = [
          "s3:GetBucketLocation"
        ]
        Resource = aws_s3_bucket.analytics.arn
      },
      {
        Sid    = "S3ListCuratedPrefix"
        Effect = "Allow"
        Action = [
          "s3:ListBucket"
        ]
        Resource = aws_s3_bucket.analytics.arn
        Condition = {
          StringLike = {
            "s3:prefix" = [
              "${local.curated_prefix}/*"
            ]
          }
        }
      },
      {
        Sid    = "S3ListAthenaResultsPrefix"
        Effect = "Allow"
        Action = [
          "s3:ListBucket",
          "s3:ListBucketMultipartUploads"
        ]
        Resource = aws_s3_bucket.analytics.arn
        Condition = {
          StringLike = {
            "s3:prefix" = [
              "${local.athena_results_prefix}/*"
            ]
          }
        }
      },
      {
        Sid    = "S3ReadCuratedData"
        Effect = "Allow"
        Action = [
          "s3:GetObject"
        ]
        Resource = "${aws_s3_bucket.analytics.arn}/${local.curated_prefix}/*"
      },
      {
        Sid    = "S3AthenaResultsReadWrite"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:AbortMultipartUpload"
        ]
        Resource = "${aws_s3_bucket.analytics.arn}/${local.athena_results_prefix}/*"
      }
    ]
  })
}

resource "aws_iam_user" "tableau" {
  count = var.create_tableau_iam_user ? 1 : 0
  name  = var.tableau_iam_user_name

  tags = merge(local.merged_tags, {
    Name = var.tableau_iam_user_name
  })
}

resource "aws_iam_user_policy_attachment" "tableau" {
  count      = var.create_tableau_iam_user ? 1 : 0
  user       = aws_iam_user.tableau[0].name
  policy_arn = aws_iam_policy.tableau_athena.arn
}
