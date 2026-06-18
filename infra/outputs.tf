output "analytics_bucket_name" {
  description = "S3 bucket used for raw exports, curated Parquet, Athena results, and Glue assets."
  value       = aws_s3_bucket.analytics.id
}

output "raw_s3_prefix" {
  description = "S3 prefix for raw DynamoDB exports."
  value       = local.raw_prefix
}

output "curated_s3_prefix" {
  description = "S3 prefix for curated Parquet data."
  value       = local.curated_prefix
}

output "athena_results_s3_path" {
  description = "S3 path for Athena query results."
  value       = "s3://${aws_s3_bucket.analytics.id}/${local.athena_results_prefix}/"
}

output "glue_database_name" {
  description = "Glue Data Catalog database name."
  value       = aws_glue_catalog_database.analytics.name
}

output "glue_job_name" {
  description = "Glue ETL job name."
  value       = aws_glue_job.dynamodb_to_parquet.name
}

output "glue_crawler_names" {
  description = "Glue crawler names when crawlers are enabled."
  value       = var.enable_glue_crawler ? [for c in aws_glue_crawler.curated : c.name] : []
}

output "athena_workgroup_name" {
  description = "Athena workgroup for Tableau reporting."
  value       = aws_athena_workgroup.reporting.name
}

output "step_function_arn" {
  description = "ARN of the reporting pipeline Step Functions state machine."
  value       = aws_sfn_state_machine.reporting_pipeline.arn
}

output "eventbridge_schedule_name" {
  description = "EventBridge Scheduler schedule name for the daily pipeline."
  value       = aws_scheduler_schedule.daily_reporting.name
}

output "start_export_lambda_name" {
  description = "Lambda function that starts DynamoDB exports."
  value       = aws_lambda_function.start_export.function_name
}

output "check_export_lambda_name" {
  description = "Lambda function that checks DynamoDB export status."
  value       = aws_lambda_function.check_export.function_name
}

output "sample_dynamodb_table_names" {
  description = "Physical names of sample DynamoDB tables when create_sample_tables is true."
  value       = var.create_sample_tables ? values(local.sample_table_names) : []
}

output "sample_dynamodb_table_arns" {
  description = "ARNs of sample DynamoDB tables when create_sample_tables is true."
  value       = var.create_sample_tables ? values(local.sample_table_arns) : []
}

output "reporting_tables" {
  description = "Configured reporting tables passed to the Step Functions workflow."
  value       = local.reporting_tables
}

output "tableau_iam_user_name" {
  description = "IAM user name for Tableau when create_tableau_iam_user is true."
  value       = var.create_tableau_iam_user ? aws_iam_user.tableau[0].name : null
}

output "tableau_policy_arn" {
  description = "IAM policy ARN for Tableau Athena access (attach to user or role)."
  value       = aws_iam_policy.tableau_athena.arn
}

output "tableau_connection" {
  description = "Connection settings for Tableau Amazon Athena connector."
  value = {
    region              = var.aws_region
    data_catalog        = local.athena_data_catalog_name
    database            = aws_glue_catalog_database.analytics.name
    workgroup           = aws_athena_workgroup.reporting.name
    s3_staging_dir      = "s3://${aws_s3_bucket.analytics.id}/${local.athena_results_prefix}/"
    analytics_bucket    = aws_s3_bucket.analytics.id
    iam_user            = var.create_tableau_iam_user ? aws_iam_user.tableau[0].name : null
    iam_policy_arn      = aws_iam_policy.tableau_athena.arn
    access_key_command  = var.create_tableau_iam_user ? "aws iam create-access-key --user-name ${aws_iam_user.tableau[0].name}" : "Attach ${aws_iam_policy.tableau_athena.arn} to your IAM user, then use that user's access keys"
  }
}
