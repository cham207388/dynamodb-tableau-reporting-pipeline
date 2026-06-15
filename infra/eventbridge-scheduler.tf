resource "aws_scheduler_schedule" "daily_reporting" {
  name       = "${local.name_prefix}-daily-reporting"
  group_name = "default"

  flexible_time_window {
    mode = "OFF"
  }

  schedule_expression          = var.export_schedule_expression
  schedule_expression_timezone = "UTC"
  state                        = "ENABLED"

  target {
    arn      = aws_sfn_state_machine.reporting_pipeline.arn
    role_arn = aws_iam_role.scheduler.arn

    input = local.scheduler_input
  }
}
