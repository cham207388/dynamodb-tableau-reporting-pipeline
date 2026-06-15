# ETL DynamoDB to Tableau Prompt

You are an experienced AWS Cloud Engineer, Terraform/OpenTofu engineer, data lake engineer, serverless engineer, and BI reporting architect.

I need you to create a complete Terraform-based AWS infrastructure project for a serverless DynamoDB-to-Tableau reporting pipeline.

The goal is to export DynamoDB data into Amazon S3, transform the raw DynamoDB export into analytics-friendly Parquet, register the curated data in AWS Glue Data Catalog, query it with Amazon Athena, and allow Tableau to connect to Athena for reporting without adding read pressure to DynamoDB.

Use clean, current Terraform AWS provider patterns.

Project name:
dynamodb-tableau-reporting-pipeline

Primary architecture:

DynamoDB tables
  → Point-in-Time Recovery enabled
  → Daily PITR-based export to S3 raw zone
  → Glue ETL job transforms raw DynamoDB JSON or Amazon Ion into flattened Parquet
  → Curated S3 zone
  → Glue Data Catalog database/tables
  → Athena Workgroup
  → Tableau connects to Athena

Important architecture requirements:

1. Terraform should provision the AWS infrastructure.
2. Terraform should not be responsible for running the daily data export directly through terraform apply.
3. Daily runtime execution should be handled by AWS services:
   - EventBridge Scheduler
   - Step Functions
   - Lambda functions
   - Glue Job
   - Optional Glue Crawler
4. DynamoDB export must use PITR-based ExportTableToPointInTime.
5. DynamoDB export to S3 supports DYNAMODB_JSON and ION.
6. DynamoDB export does not directly produce Parquet.
7. Parquet must be produced by the Glue ETL transformation layer.
8. Use full DynamoDB exports for the first implementation.
9. Include clear README notes that incremental exports can be added later for larger tables.
10. Use least-privilege IAM.
11. Do not use AmazonAthenaFullAccess.
12. Do not grant Tableau write access to raw or curated data.
13. Use S3 prefixes for:
    - raw DynamoDB exports
    - curated Parquet data
    - Athena query results
    - Glue temp data
    - Glue scripts
    - Lambda artifacts
14. The output should be beginner-friendly but production-aware.
15. Include a full README explaining the AWS architecture, deployment process, automated daily operations, manual testing/reruns, and Tableau-side setup.
16. Include comments where schema-specific customization is required.
17. Avoid hardcoding account IDs, regions, ARNs, or credentials.
18. Support deployment into dev/test first.
19. Support both sample/demo DynamoDB tables and existing production DynamoDB tables.
20. The demo/test mode should be fully end-to-end testable with seed data and Tableau dashboards.

Create the following folder structure:

dynamodb-tableau-reporting-pipeline/
├── README.md
├── terraform.tfvars.example
├── versions.tf
├── provider.tf
├── variables.tf
├── outputs.tf
├── locals.tf
├── s3.tf
├── dynamodb.tf
├── iam-lambda.tf
├── iam-stepfunctions.tf
├── iam-scheduler.tf
├── iam-glue.tf
├── iam-athena-tableau.tf
├── lambda.tf
├── eventbridge-scheduler.tf
├── step-functions.tf
├── glue.tf
├── athena.tf
├── cloudwatch.tf
├── scripts/
│   ├── start_export.py
│   ├── check_export.py
│   └── dynamodb_to_parquet.py
├── state-machines/
│   └── reporting-pipeline.asl.json
└── seed-data/
    ├── README.md
    ├── requirements.txt
    └── seed_dynamodb_reporting_data.py

Terraform requirements:

1. versions.tf

   - Require Terraform >= 1.6.0.
   - Use the AWS provider with a current stable version constraint.
   - Use the archive provider for packaging Lambda functions if needed.

2. provider.tf

   - Configure the AWS provider using var.aws_region.
   - Do not hardcode credentials.
   - Support normal AWS authentication through environment variables, AWS profiles, or role-based authentication.

3. variables.tf

   Include variables for:

   Core variables:
   - aws_region
   - project_name
   - environment
   - common_tags

   DynamoDB variables:
   - create_sample_tables
   - sample_table_prefix
   - dynamodb_deletion_protection_enabled
   - create_dynamodb_table
   - dynamodb_table_name
   - dynamodb_table_arn
   - dynamodb_hash_key
   - dynamodb_range_key
   - reporting_tables
   - export_all_sample_tables

   S3 variables:
   - analytics_bucket_name
   - raw_export_retention_days
   - athena_results_retention_days

   Export variables:
   - export_format
   - export_schedule_expression
   - export_polling_seconds

   Glue variables:
   - glue_database_name
   - glue_job_name
   - glue_version
   - glue_worker_type
   - glue_number_of_workers
   - enable_glue_crawler

   Athena variables:
   - athena_workgroup_name

   Tableau IAM variables:
   - create_tableau_iam_user
   - tableau_iam_user_name

   CloudWatch variables:
   - cloudwatch_log_retention_days
   - enable_cloudwatch_alarms

   Add validation for export_format.

   Allowed values:
   - DYNAMODB_JSON
   - ION

   Default:
   DYNAMODB_JSON

   Add validation for environment if practical:
   - dev
   - test
   - staging
   - prod

4. locals.tf

   Define consistent names and S3 prefixes:

   - raw/dynamodb/
   - curated/
   - athena-results/
   - glue-temp/
   - scripts/
   - lambda-artifacts/

   Also define standard resource name prefixes using:

   <project_name>-<environment>

   Define sample table logical names:

   - customers
   - products
   - orders
   - order_items
   - payments
   - inventory_events

   Define sample DynamoDB physical table names:

   - <environment>-reporting-customers
   - <environment>-reporting-products
   - <environment>-reporting-orders
   - <environment>-reporting-order-items
   - <environment>-reporting-payments
   - <environment>-reporting-inventory-events

   Define curated table names for Glue/Athena:

   - customers
   - products
   - orders
   - order_items
   - payments
   - inventory_events

5. s3.tf

   Create the analytics S3 bucket.

   Enable:

   - S3 block public access
   - Server-side encryption using SSE-S3 by default
   - Versioning
   - Lifecycle rule for raw exports using var.raw_export_retention_days
   - Lifecycle rule for Athena query results using var.athena_results_retention_days
   - Lifecycle rule for Glue temp files if appropriate

   Add comments explaining that production deployments may prefer SSE-KMS with a customer-managed KMS key.

   Upload the Glue ETL script to:

   s3://<bucket>/scripts/dynamodb_to_parquet.py

6. dynamodb.tf

   Support three modes:

   Mode A: Demo/Test Multi-Table Mode

   - create_sample_tables = true
   - Terraform creates multiple sample DynamoDB tables for an e-commerce reporting dataset.
   - These tables must match the included seed-data script.
   - All sample tables must use PAY_PER_REQUEST billing.
   - All sample tables must have PITR enabled.
   - All sample tables must support deletion protection through var.dynamodb_deletion_protection_enabled.
   - All sample tables must be tagged consistently.
   - The pipeline should be able to export all sample tables.

   Create these sample DynamoDB tables when create_sample_tables = true:

   1. <environment>-reporting-customers

      Partition key:
      - customer_id, String

      Business attributes:
      - customer_id
      - first_name
      - last_name
      - email
      - phone
      - city
      - state
      - country
      - customer_segment
      - signup_date
      - marketing_opt_in

   2. <environment>-reporting-products

      Partition key:
      - product_id, String

      Business attributes:
      - product_id
      - product_name
      - category
      - brand
      - unit_price
      - cost
      - active

   3. <environment>-reporting-orders

      Partition key:
      - order_id, String

      Global secondary index:
      - customer_id-index
        - partition key: customer_id, String
        - projection: ALL

      Business attributes:
      - order_id
      - customer_id
      - order_date
      - order_timestamp
      - order_status
      - sales_channel
      - shipping_city
      - shipping_state
      - subtotal
      - tax
      - shipping_fee
      - discount_amount
      - order_total

   4. <environment>-reporting-order-items

      Partition key:
      - order_id, String

      Sort key:
      - line_item_id, String

      Business attributes:
      - order_id
      - line_item_id
      - product_id
      - product_name
      - category
      - quantity
      - unit_price
      - line_total

   5. <environment>-reporting-payments

      Partition key:
      - payment_id, String

      Global secondary index:
      - order_id-index
        - partition key: order_id, String
        - projection: ALL

      Business attributes:
      - payment_id
      - order_id
      - payment_date
      - payment_method
      - payment_status
      - amount
      - processor

   6. <environment>-reporting-inventory-events

      Partition key:
      - product_id, String

      Sort key:
      - event_timestamp, String

      Business attributes:
      - product_id
      - event_timestamp
      - event_type
      - quantity_change
      - warehouse
      - reason

   Important DynamoDB modeling notes:
   - DynamoDB only requires attributes that are used as keys or indexes to be declared in Terraform.
   - Non-key attributes do not need to be declared in aws_dynamodb_table.
   - Use PAY_PER_REQUEST billing for demo tables.
   - Enable PITR for every sample table.
   - Add lifecycle prevent_destroy or deletion protection support through a variable for safety.

   Mode B: Single Existing Table Mode

   - create_sample_tables = false
   - create_dynamodb_table = false
   - Terraform references one existing DynamoDB table using dynamodb_table_name and dynamodb_table_arn.
   - Terraform should not attempt to modify the existing table unless it is imported/managed by Terraform.
   - README should explain that PITR must already be enabled on the existing table.

   Mode C: Create Single Table Mode

   - create_sample_tables = false
   - create_dynamodb_table = true
   - Terraform creates a single DynamoDB table using dynamodb_table_name, dynamodb_hash_key, and optional dynamodb_range_key.
   - Enable PITR.
   - Use PAY_PER_REQUEST.
   - This mode is for basic testing outside the full demo dataset.

   Important:
   Terraform should not accidentally recreate or modify a production DynamoDB table.

7. Multi-table pipeline requirement

   The reporting pipeline should support exporting multiple DynamoDB tables.

   For demo/test mode:

   - Export all six sample reporting tables.
   - Transform each table into its own curated Parquet prefix.
   - Register each curated table in Glue/Athena.

   Curated S3 layout:

   s3://<analytics-bucket>/curated/customers/export_date=YYYY-MM-DD/
   s3://<analytics-bucket>/curated/products/export_date=YYYY-MM-DD/
   s3://<analytics-bucket>/curated/orders/export_date=YYYY-MM-DD/
   s3://<analytics-bucket>/curated/order_items/export_date=YYYY-MM-DD/
   s3://<analytics-bucket>/curated/payments/export_date=YYYY-MM-DD/
   s3://<analytics-bucket>/curated/inventory_events/export_date=YYYY-MM-DD/

   Raw S3 layout:

   s3://<analytics-bucket>/raw/dynamodb/customers/export_date=YYYY-MM-DD/execution_id=<execution-id>/
   s3://<analytics-bucket>/raw/dynamodb/products/export_date=YYYY-MM-DD/execution_id=<execution-id>/
   s3://<analytics-bucket>/raw/dynamodb/orders/export_date=YYYY-MM-DD/execution_id=<execution-id>/
   s3://<analytics-bucket>/raw/dynamodb/order_items/export_date=YYYY-MM-DD/execution_id=<execution-id>/
   s3://<analytics-bucket>/raw/dynamodb/payments/export_date=YYYY-MM-DD/execution_id=<execution-id>/
   s3://<analytics-bucket>/raw/dynamodb/inventory_events/export_date=YYYY-MM-DD/execution_id=<execution-id>/

   Athena tables:

   <glue_database>.customers
   <glue_database>.products
   <glue_database>.orders
   <glue_database>.order_items
   <glue_database>.payments
   <glue_database>.inventory_events

   The Step Functions workflow may either:

   Option A:
   - Use a Map state to loop over the configured reporting tables.
   - This is preferred if practical.

   Option B:
   - Create one workflow execution per table.
   - This is acceptable if the Map state becomes too complex.

   Prefer a Step Functions Map state if practical.

   The pipeline should accept an input list of tables shaped like:

   [
     {
       "logical_name": "orders",
       "table_name": "dev-reporting-orders",
       "table_arn": "arn:aws:dynamodb:us-east-1:123456789012:table/dev-reporting-orders",
       "raw_prefix": "raw/dynamodb/orders",
       "curated_prefix": "curated/orders"
     }
   ]

8. Lambda functions

   Create two Python Lambda functions:

   - start_export.py
   - check_export.py

   start_export.py should:

   - Accept input from Step Functions.
   - Call DynamoDB ExportTableToPointInTime.
   - Use the table ARN from input.
   - Use export_format from input or environment.
   - Write to a timestamped S3 prefix like:

     raw/dynamodb/orders/export_date=YYYY-MM-DD/execution_id=<execution-id>/

   - Return:
     - export_arn
     - logical_name
     - table_name
     - table_arn
     - s3_bucket
     - raw_prefix
     - raw_s3_path
     - curated_prefix
     - curated_s3_path
     - export_date
     - export_format

   - Be idempotent enough for safe retries where practical.
   - Log useful structured messages.

   check_export.py should:

   - Accept export_arn.
   - Call DynamoDB DescribeExport.
   - Return export status.
   - Return metadata required by the Glue job.
   - If the export status is FAILED, return or raise a clear failure with the failure reason.
   - Log useful structured messages.

9. Lambda Terraform configuration

   - Package Lambda source using archive_file.
   - Create CloudWatch log groups with retention.
   - Use Python 3.12 or latest supported Python runtime available in Lambda.
   - Use least-privilege execution role.
   - Add environment variables for:
     - LOG_LEVEL
     - EXPORT_FORMAT
     - DEFAULT_S3_BUCKET
     - DEFAULT_RAW_PREFIX
     - DEFAULT_CURATED_PREFIX

10. Step Functions

   Create a state machine definition in:

   state-machines/reporting-pipeline.asl.json

   The state machine should:

- Accept a list of reporting tables.
- Use a Map state to process each table if practical.
- For each table:
  - Invoke StartExport Lambda.
  - Wait for a configurable polling interval.
  - Invoke CheckExport Lambda.
  - Use a Choice state:
    - COMPLETED → Start Glue Job
    - IN_PROGRESS → Wait again
    - FAILED → Fail
  - Start the Glue job using Step Functions AWS SDK integration if possible.
  - Wait for Glue job completion.
  - If enable_glue_crawler = true, start Glue Crawler after Glue job completes.
  - End successfully for that table.

   Pass these arguments to the Glue job:

- --RAW_S3_PATH
- --CURATED_S3_PATH
- --TABLE_NAME
- --LOGICAL_NAME
- --EXPORT_DATE
- --EXPORT_FORMAT
- --GLUE_DATABASE_NAME

   Include clear error handling states.

   If Map state implementation is too complex, create a simpler state machine that processes a single table and document how EventBridge/Scheduler input can be adjusted or how multiple executions can be started.

1. EventBridge Scheduler

   Create an aws_scheduler_schedule that runs daily.

   Default schedule:

   cron(0 7 ** ? *)

   This means 7:00 AM UTC daily.

   The schedule should start the Step Functions state machine.

   The schedule input should include:

- s3_bucket
- export_format
- glue_database_name
- athena_workgroup_name
- reporting_tables list

   Create an IAM role that allows Scheduler to call states:StartExecution only on this state machine.

1. Glue

   Create:

- Glue Catalog database
- Glue IAM role
- Glue ETL job
- Optional Glue crawler controlled by var.enable_glue_crawler

   Glue job requirements:

- Use script at s3://<bucket>/scripts/dynamodb_to_parquet.py.
- Use configurable var.glue_version.
- Use configurable worker type and number of workers.
- Write logs to CloudWatch.
- Use least-privilege IAM.

   Glue script dynamodb_to_parquet.py should:

- Read the DynamoDB export from the raw S3 path.
- Support DYNAMODB_JSON as the primary starter format.
- Include clear TODO comments for ION support if not implemented.
- Flatten DynamoDB typed attributes into normal columns.
- Convert common DynamoDB scalar types:
  - S to string
  - N to numeric where practical
  - BOOL to boolean
  - NULL to null
  - M to nested struct or JSON string
  - L to array or JSON string
  - SS to array/string as practical
  - NS to array/numeric array as practical
- Add an export_date/report_date partition column.
- Write Parquet to the curated S3 path.
- Partition output by export_date or report_date.
- Be easy to customize for the user’s actual DynamoDB schema.
- Include comments explaining where to add business-specific transformations.

   Add table-specific transformation support for the sample dataset.

   For logical_name = customers, produce columns:
- customer_id
- first_name
- last_name
- email
- phone
- city
- state
- country
- customer_segment
- signup_date
- marketing_opt_in
- export_date

   For logical_name = products, produce columns:
- product_id
- product_name
- category
- brand
- unit_price
- cost
- active
- export_date

   For logical_name = orders, produce columns:
- order_id
- customer_id
- order_date
- order_timestamp
- order_status
- sales_channel
- shipping_city
- shipping_state
- subtotal
- tax
- shipping_fee
- discount_amount
- order_total
- export_date

   For logical_name = order_items, produce columns:
- order_id
- line_item_id
- product_id
- product_name
- category
- quantity
- unit_price
- line_total
- export_date

   For logical_name = payments, produce columns:
- payment_id
- order_id
- payment_date
- payment_method
- payment_status
- amount
- processor
- export_date

   For logical_name = inventory_events, produce columns:
- product_id
- event_timestamp
- event_type
- quantity_change
- warehouse
- reason
- export_date

   Important:
   It is acceptable to create a generic starter script, but it must clearly explain that production reporting usually requires explicit schema mapping.

1. Glue Data Catalog strategy

   Support one of these approaches:

   Option A:
   Use Glue crawlers over the curated Parquet prefixes.

   Option B:
   Create explicit Glue Catalog tables if practical.

   For the initial project, use crawlers by default because it is easier for a generic DynamoDB schema.

   Add README guidance that explicit Glue tables are better for production schema governance.

   For demo mode, create one crawler per curated table or one crawler that can discover all curated table prefixes. Choose the cleaner approach and document it.

1. Athena

   Create:

- Athena workgroup
- Enforced workgroup configuration
- S3 result location:
     s3://<analytics-bucket>/athena-results/
- Optional bytes scanned cutoff if reasonable

   Also create optional Athena named queries or include SQL examples in README for:

- Preview curated orders table
- Count rows by export_date
- Latest reporting snapshot
- Daily revenue
- Orders by status
- Top products
- Payment success rate
- Revenue by customer segment

   If creating named queries is difficult in Terraform, include them in README.

1. IAM

   Create least-privilege IAM roles and policies for:

- Lambda export role
- Step Functions role
- EventBridge Scheduler role
- Glue role
- Tableau/Athena access

   Lambda role should allow:

- dynamodb:ExportTableToPointInTime on the source table ARNs
- dynamodb:DescribeExport
- dynamodb:DescribeTable
- s3:PutObject to raw prefix if required by export
- logs permissions

   Step Functions role should allow:

- lambda:InvokeFunction on the two Lambda functions
- glue:StartJobRun
- glue:GetJobRun
- glue:GetJobRuns
- glue:StartCrawler if crawler is enabled
- glue:GetCrawler if crawler is enabled
- logs permissions where required

   Scheduler role should allow:

- states:StartExecution only on the reporting state machine

   Glue role should allow:

- s3:GetObject on raw prefix
- s3:ListBucket on analytics bucket with prefix conditions where practical
- s3:PutObject on curated prefix
- s3:GetObject on scripts prefix
- s3:PutObject on glue-temp prefix
- glue:GetDatabase
- glue:GetTable
- glue:CreateTable
- glue:UpdateTable
- glue:GetPartition
- glue:CreatePartition
- glue:BatchCreatePartition
- logs permissions

   Tableau/Athena policy should allow:

- athena:StartQueryExecution
- athena:GetQueryExecution
- athena:GetQueryResults
- athena:StopQueryExecution
- athena:GetWorkGroup
- athena:ListWorkGroups
- glue:GetDatabase
- glue:GetDatabases
- glue:GetTable
- glue:GetTables
- glue:GetPartition
- glue:GetPartitions
- s3:ListBucket on analytics bucket
- s3:GetBucketLocation
- s3:GetObject on curated prefix
- s3:GetObject, s3:PutObject, s3:DeleteObject on athena-results prefix

   Do not grant Tableau write access to raw or curated prefixes.

   Support:

- create_tableau_iam_user = true for Tableau Desktop/dev use
- create_tableau_iam_user = false to output a policy ARN that can be attached to an existing role/user

   Do not output secret access keys.

   If an IAM user is created, include README instructions for creating access keys securely outside Terraform or with a clear warning if Terraform manages them.

1. CloudWatch

   Create log groups for:

- Lambda functions
- Glue job if applicable
- Step Functions if applicable

   Use configurable retention.

   If enable_cloudwatch_alarms = true, create basic alarms for:

- Lambda errors
- Step Functions failed executions
- Glue job failures if practical

1. outputs.tf

   Add useful Terraform outputs:

- analytics_bucket_name
- raw_s3_prefix
- curated_s3_prefix
- athena_results_s3_path
- glue_database_name
- glue_job_name
- glue_crawler_names if enabled
- athena_workgroup_name
- step_function_arn
- eventbridge_schedule_name
- start_export_lambda_name
- check_export_lambda_name
- sample_dynamodb_table_names
- sample_dynamodb_table_arns
- reporting_tables
- tableau_iam_user_name if created
- tableau_policy_arn

1. Seed data requirement

   Create a seed-data folder containing:

   1. requirements.txt

      Include:
      boto3

   2. seed_dynamodb_reporting_data.py

      The script should generate and write realistic test data into the sample DynamoDB tables.

      It should create:

      - customers
      - products
      - orders
      - order items
      - payments
      - inventory events

      The generated data should support Tableau reporting use cases:

      - revenue by day
      - orders by status
      - top products
      - category revenue
      - payment success/failure rate
      - revenue by customer segment
      - revenue by state
      - inventory movement by warehouse

      The script should support command-line arguments:

      - --profile
      - --region
      - --environment
      - --customers-count
      - --products-count
      - --orders-count
      - --inventory-events-per-product
      - --dry-run

      The script should use boto3 DynamoDB batch_writer.
      It should use Decimal for numeric values because DynamoDB does not support Python float values directly.
      It should print a summary of how many records were written to each table.
      It should fail clearly if a table does not exist.
      It should use table names that match the Terraform-created sample tables:
      - <environment>-reporting-customers
      - <environment>-reporting-products
      - <environment>-reporting-orders
      - <environment>-reporting-order-items
      - <environment>-reporting-payments
      - <environment>-reporting-inventory-events

   3. seed-data/README.md

      Include instructions for:

      - creating a Python virtual environment
      - installing dependencies
      - running a dry run
      - loading data into DynamoDB
      - verifying item counts
      - troubleshooting missing tables or AWS profile/permission issues

   19. terraform.tfvars.example

   Include:

   aws_region                    = "us-east-1"
   project_name                  = "dynamodb-tableau-reporting"
   environment                   = "dev"

   create_sample_tables          = true
   sample_table_prefix           = "reporting"
   export_all_sample_tables      = true
   dynamodb_deletion_protection_enabled = false

   create_dynamodb_table         = false
   dynamodb_table_name           = "orders"
   dynamodb_table_arn            = "arn:aws:dynamodb:us-east-1:123456789012:table/orders"

   analytics_bucket_name         = "my-company-analytics-data-dev"

   export_format                 = "DYNAMODB_JSON"
   export_schedule_expression    = "cron(0 7 ** ? *)"
   export_polling_seconds        = 300

   glue_database_name            = "analytics_dev"
   glue_job_name                 = "dynamodb-to-parquet"
   glue_version                  = "4.0"
   glue_worker_type              = "G.1X"
   glue_number_of_workers        = 2
   enable_glue_crawler           = true

   athena_workgroup_name         = "tableau-reporting-dev"

   create_tableau_iam_user       = false
   tableau_iam_user_name         = "tableau-athena-dev"

   cloudwatch_log_retention_days = 14
   enable_cloudwatch_alarms      = false

   raw_export_retention_days     = 30
   athena_results_retention_days = 7

1. README.md

   Create a detailed README with these sections:

- Project overview
- Architecture diagram in text form
- What this project provisions
- What this project does not do
- Why this avoids DynamoDB reporting pressure
- Demo/test mode versus existing production table mode
- Sample DynamoDB tables
- Seed data overview
- Prerequisites
- AWS permissions required to deploy
- Terraform commands:
  - terraform init
  - terraform fmt -recursive
  - terraform validate
  - terraform plan
  - terraform apply
  - terraform destroy
- How to configure terraform.tfvars
- How to deploy in dev/test first
- How to create the sample DynamoDB tables
- How to load seed data
- How to use an existing DynamoDB table
- How to import an existing DynamoDB table into Terraform if needed
- How to confirm PITR is enabled
- How PITR export works and why it is required
- Raw vs curated S3 layout
- DynamoDB JSON vs Ion
- Why Parquet is created by Glue
- Glue transformation explanation
- Schema customization guide
- Athena workgroup explanation
- Tableau setup instructions
- Tableau IAM permissions explanation
- Automated daily operations
- Manual testing and reruns
- Troubleshooting
- Cost considerations
- Security considerations
- Production hardening recommendations

1. README Automated Daily Operations section

   Explain that the AWS-side reporting pipeline is fully automated after Terraform deployment.

   Normal daily flow:

- EventBridge Scheduler starts the Step Functions workflow automatically.
- Step Functions starts the DynamoDB export for each configured table.
- Step Functions waits for each export to complete.
- Step Functions starts the Glue ETL job for each table.
- Glue writes curated Parquet to S3.
- Glue Crawler or catalog update makes the data queryable by Athena.
- Tableau reads the curated Athena tables.

   Include operational instructions for:

- Verifying that the EventBridge schedule is enabled.
- Checking the latest Step Functions execution.
- Checking Lambda logs.
- Checking DynamoDB export status.
- Checking Glue job runs.
- Checking Glue crawler runs if enabled.
- Checking Athena tables.
- Running a sample Athena query.
- Verifying that Tableau sees the curated tables.

1. README Manual Testing and Reruns section

   Explain that manual execution is not part of normal production operation.

   Manual execution is only used for:

- Initial validation after deployment.
- Troubleshooting failed runs.
- Backfilling a missed reporting day.
- Rerunning the pipeline after fixing a Glue/schema issue.

   Include:

- How to manually start the Step Functions workflow from the AWS Console.
- How to manually start the workflow using AWS CLI.
- How to rerun safely without overwriting curated data unexpectedly.
- How to run the pipeline for one table if supported.
- How to run the pipeline for all sample tables.

1. README Tableau Setup section

   Include a dedicated section called:

   Tableau Setup

   Explain:

- Tableau should connect to Amazon Athena, not DynamoDB.
- Install the Amazon Athena JDBC driver if Tableau Desktop requires it.
- Open Tableau.
- Select the Amazon Athena connector.
- Enter the AWS region.
- Select the Athena workgroup created by Terraform.
- Use the S3 staging directory created by Terraform:
     s3://<analytics-bucket>/athena-results/
- Authenticate using an IAM user, IAM role, SSO, or the authentication method supported by the user’s Tableau environment.
- Select the Glue database created by Terraform.
- Select the curated tables, not the raw export location.
- Build reports from flattened Parquet-backed Athena tables.
- Prefer Tableau Extracts for dashboards that do not require live queries.
- Schedule Tableau extract refreshes after the AWS pipeline completion time.
- Avoid querying raw DynamoDB export data directly.
- Explain that Tableau queries Athena, Athena reads S3, and DynamoDB is not queried.

   Tableau should see these Athena tables after the pipeline runs:

- customers
- products
- orders
- order_items
- payments
- inventory_events

   Recommended Tableau relationships:

- orders.customer_id = customers.customer_id
- order_items.order_id = orders.order_id
- order_items.product_id = products.product_id
- payments.order_id = orders.order_id
- inventory_events.product_id = products.product_id

   Recommended starter dashboards:

   1. Executive Sales Overview
      - Total revenue
      - Total orders
      - Average order value
      - Revenue by day
      - Revenue by state

   2. Product Performance
      - Top products by revenue
      - Quantity sold by product
      - Revenue by category
      - Gross margin estimate

   3. Payment Health
      - Payment success rate
      - Failed payments by day
      - Revenue by payment method

   4. Customer Insights
      - Revenue by customer segment
      - Orders by city/state
      - New customers by signup date

   5. Inventory Movement
      - Inventory changes by product
      - Restocks by warehouse
      - Sales-related inventory reductions

   24. README Troubleshooting section

   Include common issues:

- PITR is not enabled on the DynamoDB table.
- DynamoDB export permission denied.
- S3 bucket policy or KMS permission errors.
- Glue cannot read raw export files.
- Glue script fails because the DynamoDB schema is nested or inconsistent.
- Glue crawler creates unexpected columns.
- Athena table has no partitions.
- Tableau cannot connect to Athena.
- Tableau can connect but cannot see the Glue database/table.
- Athena query result S3 directory permission denied.
- Queries are expensive because partitions are not used.
- Seed script fails because a table does not exist.
- Seed script fails because the AWS profile or region is wrong.
- Seed script fails because IAM lacks dynamodb:BatchWriteItem.

1. README Cost section

   Explain cost drivers:

- DynamoDB export to S3
- S3 storage
- Glue ETL worker runtime
- Athena bytes scanned
- Tableau live queries against Athena
- CloudWatch logs
- Step Functions executions
- Lambda invocations
- DynamoDB writes from the seed-data script

   Include cost optimization tips:

- Use Parquet
- Partition by export_date/report_date
- Use Tableau Extracts for frequent dashboards
- Apply S3 lifecycle policies
- Avoid querying raw JSON exports
- Avoid broad SELECT * queries in Tableau
- Use Athena workgroup limits
- Keep demo seed data small unless testing scale

1. README Production Hardening section

   Include:

- Use SSE-KMS with customer-managed KMS key
- Add CloudWatch alarms and SNS notifications
- Add failure notifications from Step Functions
- Use Lake Formation for fine-grained access control
- Use explicit Glue Catalog tables instead of crawlers
- Use Apache Iceberg for upserts/merges and incremental exports
- Add data quality checks
- Add schema evolution controls
- Add separate buckets/accounts for raw and curated data if needed
- Add CI/CD for Terraform
- Use remote Terraform backend with S3 and DynamoDB/S3 lock file
- Avoid managing Tableau access keys in Terraform state
- Use IAM Identity Center or role-based authentication for Tableau Server where possible

1. Code quality expectations

- Use clean Terraform formatting.
- Use consistent naming.
- Add comments where helpful.
- Avoid hardcoding account IDs.
- Use data.aws_caller_identity.current.
- Use data.aws_region.current where useful.
- Use least-privilege IAM policies.
- Keep the project modular enough to understand.
- Make the project easy to customize.
- Make it safe for dev/test first.
- Include examples in terraform.tfvars.example.
- Ensure terraform fmt-compatible code.
- Ensure variable names are clear and consistent.
- Include meaningful outputs.
- Avoid creating secrets or access keys in Terraform state unless explicitly documented and optional.

1. Final deliverables

   Create:

- All Terraform files.
- Python Lambda scripts.
- Glue ETL starter script.
- Step Functions ASL JSON.
- README.md.
- terraform.tfvars.example.
- seed-data/README.md.
- seed-data/requirements.txt.
- seed-data/seed_dynamodb_reporting_data.py.

   The final project should be deployable with:

   terraform init
   terraform fmt -recursive
   terraform validate
   terraform plan
   terraform apply

Important final notes:

- DynamoDB export to S3 supports DYNAMODB_JSON and ION, not direct Parquet.
- Parquet is produced by Glue ETL.
- Terraform provisions infrastructure; AWS services run the daily pipeline.
- The AWS-side daily reporting pipeline should be fully automated after deployment.
- Manual Step Functions execution is only for testing, troubleshooting, reruns, and backfills.
- The generic DynamoDB JSON flattening script is a starter and likely needs schema-specific customization.
- For the sample dataset, include explicit transformation logic for the six sample tables.
- For production, strongly recommend curated Parquet tables with explicit schema governance.
- For larger tables, add incremental exports after the initial full export.
- For upsert/merge reporting tables, consider Apache Iceberg.