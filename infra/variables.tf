# ------------------------------------------------------------------------------
# Core variables
# ------------------------------------------------------------------------------

variable "aws_region" {
  description = "AWS region where resources are deployed."
  type        = string
}

variable "project_name" {
  description = "Project name used for resource naming and tagging."
  type        = string
}

variable "environment" {
  description = "Deployment environment (dev, test, staging, prod)."
  type        = string

  validation {
    condition     = contains(["dev", "test", "staging", "prod"], var.environment)
    error_message = "environment must be one of: dev, test, staging, prod."
  }
}

variable "common_tags" {
  description = "Additional tags applied to all resources."
  type        = map(string)
  default     = {}
}

# ------------------------------------------------------------------------------
# DynamoDB variables
# ------------------------------------------------------------------------------

variable "create_sample_tables" {
  description = "When true, create the six sample e-commerce DynamoDB tables for demo/test mode."
  type        = bool
  default     = true
}

variable "sample_table_prefix" {
  description = "Logical prefix used in sample DynamoDB table names (e.g. reporting in dev-reporting-orders)."
  type        = string
  default     = "reporting"
}

variable "dynamodb_deletion_protection_enabled" {
  description = "Enable deletion protection on Terraform-managed DynamoDB tables."
  type        = bool
  default     = false
}

variable "create_dynamodb_table" {
  description = "When true and create_sample_tables is false, create a single custom DynamoDB table."
  type        = bool
  default     = false
}

variable "dynamodb_table_name" {
  description = "Name of an existing DynamoDB table (Mode B) or the table to create (Mode C)."
  type        = string
  default     = ""
}

variable "dynamodb_table_arn" {
  description = "ARN of an existing DynamoDB table when referencing a table not managed by Terraform (Mode B)."
  type        = string
  default     = ""
}

variable "dynamodb_hash_key" {
  description = "Partition key attribute name for Mode C single-table creation."
  type        = string
  default     = "id"
}

variable "dynamodb_range_key" {
  description = "Optional sort key attribute name for Mode C single-table creation."
  type        = string
  default     = null
}

variable "reporting_tables" {
  description = <<-EOT
    List of DynamoDB tables to export. Each object should include:
    logical_name, table_name, table_arn, raw_prefix, curated_prefix.
    When empty, Terraform derives the list from sample tables or the single configured table.
  EOT
  type = list(object({
    logical_name   = string
    table_name     = string
    table_arn      = string
    raw_prefix     = string
    curated_prefix = string
  }))
  default = []
}

variable "export_all_sample_tables" {
  description = "When true with create_sample_tables, export all six sample tables in the pipeline."
  type        = bool
  default     = true
}

# ------------------------------------------------------------------------------
# S3 variables
# ------------------------------------------------------------------------------

variable "analytics_bucket_name" {
  description = "Globally unique S3 bucket name for raw exports, curated Parquet, Athena results, and Glue assets."
  type        = string
}

variable "analytics_bucket_force_destroy" {
  description = "Delete all bucket objects on terraform destroy so the bucket can be removed when non-empty."
  type        = bool
  default     = false
}

variable "enable_analytics_bucket_versioning" {
  description = "Enable S3 object versioning on the analytics bucket. Disable for demo stacks to simplify destroy."
  type        = bool
  default     = true
}

variable "raw_export_retention_days" {
  description = "Number of days to retain raw DynamoDB exports in S3 before lifecycle expiration."
  type        = number
  default     = 30
}

variable "athena_results_retention_days" {
  description = "Number of days to retain Athena query results in S3 before lifecycle expiration."
  type        = number
  default     = 7
}

# ------------------------------------------------------------------------------
# Export variables
# ------------------------------------------------------------------------------

variable "export_format" {
  description = "DynamoDB export format: DYNAMODB_JSON or ION."
  type        = string
  default     = "DYNAMODB_JSON"

  validation {
    condition     = contains(["DYNAMODB_JSON", "ION"], var.export_format)
    error_message = "export_format must be DYNAMODB_JSON or ION."
  }
}

variable "export_schedule_expression" {
  description = "EventBridge Scheduler cron expression for the daily export pipeline."
  type        = string
  default     = "cron(0 7 * * ? *)"
}

variable "export_polling_seconds" {
  description = "Seconds to wait between DynamoDB export status checks in Step Functions."
  type        = number
  default     = 300
}

# ------------------------------------------------------------------------------
# Glue variables
# ------------------------------------------------------------------------------

variable "glue_database_name" {
  description = "Glue Data Catalog database name for curated reporting tables."
  type        = string
}

variable "glue_job_name" {
  description = "Name of the Glue ETL job that transforms raw exports to Parquet."
  type        = string
}

variable "glue_version" {
  description = "Glue version for the ETL job (e.g. 4.0)."
  type        = string
  default     = "4.0"
}

variable "glue_worker_type" {
  description = "Glue worker type (e.g. G.1X, G.2X)."
  type        = string
  default     = "G.1X"
}

variable "glue_number_of_workers" {
  description = "Number of Glue workers for the ETL job."
  type        = number
  default     = 2
}

variable "enable_glue_crawler" {
  description = "When true, run Glue crawlers after ETL to register curated Parquet in the Data Catalog."
  type        = bool
  default     = true
}

# ------------------------------------------------------------------------------
# Athena variables
# ------------------------------------------------------------------------------

variable "athena_workgroup_name" {
  description = "Athena workgroup name for Tableau and ad-hoc reporting queries."
  type        = string
}

variable "athena_workgroup_force_destroy" {
  description = "Delete the Athena workgroup and its named queries/history on terraform destroy."
  type        = bool
  default     = false
}

# ------------------------------------------------------------------------------
# Tableau IAM variables
# ------------------------------------------------------------------------------

variable "create_tableau_iam_user" {
  description = "When true, create a dedicated IAM user for Tableau Desktop/dev use. Otherwise only output the policy ARN."
  type        = bool
  default     = false
}

variable "tableau_iam_user_name" {
  description = "IAM user name when create_tableau_iam_user is true."
  type        = string
  default     = "tableau-athena"
}

# ------------------------------------------------------------------------------
# CloudWatch variables
# ------------------------------------------------------------------------------

variable "cloudwatch_log_retention_days" {
  description = "CloudWatch Logs retention in days for Lambda, Glue, and Step Functions."
  type        = number
  default     = 14
}

variable "enable_cloudwatch_alarms" {
  description = "When true, create basic CloudWatch alarms for Lambda, Step Functions, and Glue failures."
  type        = bool
  default     = false
}
