resource "aws_sfn_state_machine" "reporting_pipeline" {
  name     = "${local.name_prefix}-reporting-pipeline"
  role_arn = aws_iam_role.step_functions.arn

  definition = templatefile("${path.module}/../state-machines/reporting-pipeline.asl.json", {
    start_export_lambda_arn  = aws_lambda_function.start_export.arn
    check_export_lambda_arn  = aws_lambda_function.check_export.arn
    glue_job_name            = aws_glue_job.dynamodb_to_parquet.name
    export_polling_seconds   = var.export_polling_seconds
    glue_success_next_state  = var.enable_glue_crawler ? "StartCrawler" : "TableSucceeded"
    glue_crawler_name_prefix = "${local.name_prefix}-crawler"
  })

  logging_configuration {
    log_destination        = "${aws_cloudwatch_log_group.step_functions.arn}:*"
    include_execution_data = true
    level                  = "ERROR"
  }

  depends_on = [
    aws_iam_role_policy.step_functions,
    aws_cloudwatch_log_group.step_functions,
  ]

  tags = {
    Name = "${local.name_prefix}-reporting-pipeline"
  }
}
