locals {
  name_prefix = "${var.project_name}-${var.environment}"

  merged_tags = merge(
    {
      Project     = var.project_name
      Environment = var.environment
      ManagedBy   = "terraform"
    },
    var.common_tags
  )

  # S3 key prefixes (no leading slash)
  raw_prefix              = "raw/dynamodb"
  curated_prefix          = "curated"
  athena_results_prefix   = "athena-results"
  glue_temp_prefix        = "glue-temp"
  scripts_prefix          = "scripts"
  lambda_artifacts_prefix = "lambda-artifacts"

  # Sample table logical names used in curated paths and Glue/Athena
  sample_logical_names = [
    "customers",
    "products",
    "orders",
    "order_items",
    "payments",
    "inventory_events",
  ]

  # Physical DynamoDB table names for demo mode
  sample_table_names = {
    customers        = "${var.environment}-${var.sample_table_prefix}-customers"
    products         = "${var.environment}-${var.sample_table_prefix}-products"
    orders           = "${var.environment}-${var.sample_table_prefix}-orders"
    order_items      = "${var.environment}-${var.sample_table_prefix}-order-items"
    payments         = "${var.environment}-${var.sample_table_prefix}-payments"
    inventory_events = "${var.environment}-${var.sample_table_prefix}-inventory-events"
  }

  sample_table_arns = {
    for logical_name, table_name in local.sample_table_names :
    logical_name => "arn:aws:dynamodb:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:table/${table_name}"
  }

  # Single custom table ARN when created by Terraform (Mode C)
  created_single_table_arn = var.create_dynamodb_table && !var.create_sample_tables ? (
    "arn:aws:dynamodb:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:table/${var.dynamodb_table_name}"
  ) : null

  # Reporting tables list passed to Step Functions / Scheduler
  default_sample_reporting_tables = [
    for logical_name in local.sample_logical_names : {
      logical_name   = logical_name
      table_name     = local.sample_table_names[logical_name]
      table_arn      = local.sample_table_arns[logical_name]
      raw_prefix     = "${local.raw_prefix}/${logical_name}"
      curated_prefix = "${local.curated_prefix}/${logical_name}"
    }
  ]

  single_table_reporting_tables = var.dynamodb_table_name != "" ? [
    {
      logical_name = replace(var.dynamodb_table_name, "-", "_")
      table_name   = var.dynamodb_table_name
      table_arn = coalesce(
        var.dynamodb_table_arn != "" ? var.dynamodb_table_arn : null,
        local.created_single_table_arn
      )
      raw_prefix     = "${local.raw_prefix}/${replace(var.dynamodb_table_name, "-", "_")}"
      curated_prefix = "${local.curated_prefix}/${replace(var.dynamodb_table_name, "-", "_")}"
    }
  ] : []

  reporting_tables = length(var.reporting_tables) > 0 ? var.reporting_tables : (
    var.create_sample_tables && var.export_all_sample_tables ? local.default_sample_reporting_tables : local.single_table_reporting_tables
  )

  reporting_table_arns = [for t in local.reporting_tables : t.table_arn]

  glue_script_s3_key = "${local.scripts_prefix}/dynamodb_to_parquet.py"

  scheduler_input = jsonencode({
    s3_bucket             = var.analytics_bucket_name
    export_format         = var.export_format
    glue_database_name    = var.glue_database_name
    athena_workgroup_name = var.athena_workgroup_name
    reporting_tables      = local.reporting_tables
  })
}
