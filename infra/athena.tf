resource "aws_athena_workgroup" "reporting" {
  name          = var.athena_workgroup_name
  force_destroy = var.athena_workgroup_force_destroy

  configuration {
    enforce_workgroup_configuration    = true
    publish_cloudwatch_metrics_enabled = true

    result_configuration {
      output_location = "s3://${aws_s3_bucket.analytics.id}/${local.athena_results_prefix}/"

      encryption_configuration {
        encryption_option = "SSE_S3"
      }
    }

    bytes_scanned_cutoff_per_query = 10737418240 # 10 GB
  }

  tags = {
    Name = var.athena_workgroup_name
  }
}

resource "aws_athena_named_query" "preview_orders" {
  name        = "${local.name_prefix}-preview-orders"
  workgroup   = aws_athena_workgroup.reporting.name
  database    = aws_glue_catalog_database.analytics.name
  description = "Preview curated orders for the latest export_date partition"

  query = <<-SQL
    SELECT *
    FROM ${aws_glue_catalog_database.analytics.name}.orders
    WHERE export_date = (
      SELECT MAX(export_date) FROM ${aws_glue_catalog_database.analytics.name}.orders
    )
    LIMIT 100;
  SQL
}

resource "aws_athena_named_query" "daily_revenue" {
  name        = "${local.name_prefix}-daily-revenue"
  workgroup   = aws_athena_workgroup.reporting.name
  database    = aws_glue_catalog_database.analytics.name
  description = "Daily revenue from curated orders"

  query = <<-SQL
    SELECT export_date, SUM(CAST(order_total AS double)) AS revenue
    FROM ${aws_glue_catalog_database.analytics.name}.orders
    GROUP BY export_date
    ORDER BY export_date DESC;
  SQL
}

resource "aws_athena_named_query" "payment_success_rate" {
  name        = "${local.name_prefix}-payment-success-rate"
  workgroup   = aws_athena_workgroup.reporting.name
  database    = aws_glue_catalog_database.analytics.name
  description = "Payment success rate by export_date"

  query = <<-SQL
    SELECT
      export_date,
      SUM(CASE WHEN payment_status = 'succeeded' THEN 1 ELSE 0 END) AS succeeded_payments,
      COUNT(*) AS total_payments,
      CAST(SUM(CASE WHEN payment_status = 'succeeded' THEN 1 ELSE 0 END) AS double) / COUNT(*) AS success_rate
    FROM ${aws_glue_catalog_database.analytics.name}.payments
    GROUP BY export_date
    ORDER BY export_date DESC;
  SQL
}
