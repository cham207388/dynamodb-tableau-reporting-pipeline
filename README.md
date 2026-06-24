# DynamoDB to Tableau Reporting Pipeline

Terraform-based AWS infrastructure for a serverless reporting pipeline that exports DynamoDB data to S3, transforms exports into analytics-friendly Parquet with AWS Glue, registers curated tables in the Glue Data Catalog, and exposes them to Tableau through Amazon Athena.

DynamoDB is never queried for reporting workloads after this pipeline is deployed.

## Architecture

DynamoDB holds the **source of truth** for operational data. Tableau reads **processed, curated data** through Athena so reporting workloads never scan or query production DynamoDB tables.

### Architecture diagram

```mermaid
flowchart LR
  subgraph source [Source]
    DDB[(DynamoDB\nSource of truth)]
  end

  subgraph pipeline [Daily pipeline]
    L[Lambda\nExport control]
    S3[(S3\nAnalytics bucket)]
    G[Glue\nETL transform]
  end

  subgraph reporting [Reporting]
    ATH[Athena\nSQL engine]
    TAB[Tableau\nDashboards]
  end

  L -->|"start / monitor export"| DDB
  DDB -->|"PITR export (raw JSON)"| S3
  S3 -->|"read raw"| G
  G -->|"write Parquet (curated)"| S3
  ATH -->|"read curated data"| S3
  TAB -->|"JDBC queries"| ATH
```

### Pipeline in plain English

```
EventBridge Scheduler  →  "Wake up every day and start the pipeline"
Step Functions         →  "Run each step in order, one table at a time"
Lambda                 →  "Start the export and check when it's finished"
DynamoDB               →  "Here's a snapshot of my data" (export)
S3 (raw)               →  "Store the snapshot files"
Glue                   →  "Clean it up and save as Parquet"
S3 (curated)           →  "Store the report-ready data"
Athena                 →  "Run SQL on that data"
Tableau                →  "Show charts to users"
```

EventBridge kicks off the job on a schedule. Step Functions orchestrates the sequence (export → wait → transform → catalog). Lambda handles the export API calls because DynamoDB exports are asynchronous—you need something to start them and poll until they complete.

### Pipeline stages

| Stage | What happens |
|-------|----------------|
| **1. Trigger** | EventBridge Scheduler starts the job |
| **2. Orchestrate** | Step Functions runs the steps in order per table |
| **3. Export** | Lambda starts/monitors DynamoDB PITR export → raw files land in S3 |
| **4. Transform** | Glue turns raw JSON into curated Parquet in S3 |
| **5. Catalog** | Glue Crawler (optional) registers tables for Athena |
| **6. Consume** | Athena/Tableau query the curated data (outside the scheduled run) |

Export is one stage inside the pipeline—not the whole pipeline.

### Simple mental model

```
Pipeline  = export + transform + catalog registration
            (automated daily)

Reporting = Athena + Tableau querying curated data
            (whenever users open dashboards)
```

- **Export** = “Copy a snapshot out of DynamoDB”
- **Pipeline** = “Copy it out, clean it up, store it for reporting, and keep doing that every day”

### Service responsibilities

| Service | Responsibility | Communicates with |
|---------|----------------|-------------------|
| **EventBridge Scheduler** | Fires the pipeline on a daily cron (default 07:00 UTC). Passes the list of reporting tables to Step Functions. | Step Functions |
| **Step Functions** | Orchestrates the full per-table workflow: export → poll → Glue ETL → optional crawler. Processes tables sequentially (`MaxConcurrency=1`). | Lambda, Glue, Glue Crawler (optional) |
| **DynamoDB** | Stores operational source-of-truth data. Provides point-in-time recovery (PITR) snapshots for offline export—no interactive reporting queries. | Lambda (export API), S3 (native export write to `raw/`) |
| **Lambda** | Starts and monitors DynamoDB PITR exports (`ExportTableToPointInTime`, `DescribeExport`). Invoked by Step Functions on a daily schedule. | DynamoDB, Step Functions |
| **S3** | Central analytics storage: raw DynamoDB exports, curated Parquet, Athena query results, and Glue scratch space. | DynamoDB (receives exports), Glue (read raw / write curated), Athena (read curated / write results) |
| **Glue** | Transforms raw DynamoDB JSON into analytics-ready Parquet. Optionally registers table metadata in the Glue Data Catalog for Athena. | S3, Step Functions |
| **Athena** | Serverless SQL engine for reporting. Queries curated Parquet in S3 through the Glue Data Catalog. Enforces result location and scan limits. | S3, Glue Data Catalog, Tableau |
| **Tableau** | BI and dashboard layer. Connects via the Athena connector (JDBC). Reads processed data only—never queries DynamoDB directly. | Athena |

For the full L2 architecture with orchestration, IAM, and observability details, see [`architecture.draw.io.md`](architecture.draw.io.md) and [`architecture.drawio`](architecture.drawio).

### Pipeline flow (detailed)

```
DynamoDB tables (PITR enabled)
  -> EventBridge Scheduler (daily)
  -> Step Functions (Map per reporting table)
      -> Lambda start_export (ExportTableToPointInTime)
      -> Lambda check_export (DescribeExport polling)
      -> Glue ETL job (raw JSON -> curated Parquet)
      -> Glue Crawler (optional, registers Athena tables)
  -> Athena workgroup
  -> Tableau (Athena connector)
```

### S3 layout

| Prefix | Purpose |
|--------|---------|
| `raw/dynamodb/<table>/export_date=YYYY-MM-DD/execution_id=<id>/` | Raw DynamoDB exports |
| `curated/<table>/export_date=YYYY-MM-DD/` | Curated Parquet |
| `athena-results/` | Athena query output |
| `glue-temp/` | Glue scratch space |
| `scripts/` | Glue ETL scripts |
| `lambda-artifacts/` | Reserved for future Lambda packaging |

## What This Project Provisions

- S3 analytics bucket with encryption, versioning, and lifecycle rules
- Optional sample DynamoDB tables or references to existing tables
- Lambda functions to start and monitor DynamoDB PITR exports
- Step Functions workflow with Map state for multi-table processing
- EventBridge Scheduler for daily automated runs
- Glue database, ETL job, and optional per-table crawlers
- Athena workgroup with enforced result location
- Least-privilege IAM roles and optional Tableau IAM user/policy
- CloudWatch log groups and optional alarms

## What This Project Does Not Do

- Run exports directly from `terraform apply`
- Produce Parquet directly from DynamoDB export
- Grant Tableau write access to raw or curated data
- Manage Tableau dashboards or extracts in Terraform
- Create IAM access keys in Terraform state by default

## Why This Avoids DynamoDB Reporting Pressure

Tableau and analysts query Athena, which reads curated Parquet in S3. DynamoDB is only used for the native PITR export API, not for interactive reporting scans.

## Deployment Modes

### Demo/Test mode

```hcl
create_sample_tables     = true
export_all_sample_tables = true
```

Creates six sample e-commerce tables and exports all of them.

### Existing production table mode

```hcl
create_sample_tables  = false
create_dynamodb_table = false
dynamodb_table_name   = "orders"
dynamodb_table_arn    = "arn:aws:dynamodb:REGION:ACCOUNT:table/orders"
```

Terraform references the existing table. Ensure PITR is already enabled.

### Create single custom table mode

```hcl
create_sample_tables  = false
create_dynamodb_table = true
dynamodb_table_name   = "my-test-table"
dynamodb_hash_key     = "id"
```

## Sample DynamoDB Tables

When `create_sample_tables = true`, Terraform creates:

| Logical name | Physical table | Keys |
|--------------|----------------|------|
| customers | `<env>-reporting-customers` | `customer_id` |
| products | `<env>-reporting-products` | `product_id` |
| orders | `<env>-reporting-orders` | `order_id`, GSI `customer_id-index` |
| order_items | `<env>-reporting-order-items` | `order_id`, `line_item_id` |
| payments | `<env>-reporting-payments` | `payment_id`, GSI `order_id-index` |
| inventory_events | `<env>-reporting-inventory-events` | `product_id`, `event_timestamp` |

## Seed Data

See [seed-data/README.md](seed-data/README.md). The seed script generates customers, products, orders, order items, payments, and inventory events suitable for Tableau dashboards.

## Prerequisites

- Terraform >= 1.6.0
- AWS CLI configured
- An AWS account and region
- A globally unique S3 bucket name
- Permissions to create IAM, Lambda, Step Functions, Glue, Athena, DynamoDB, S3, EventBridge Scheduler, and CloudWatch resources

## Terraform Commands

Terraform lives in [`infra/`](infra/). Use environment-specific var files:

| File | Purpose |
|------|---------|
| `infra/terraform.demo.tfvars` | Demo stack with sample tables and seed data |
| `infra/terraform.prod.tfvars` | Production stack with existing DynamoDB tables |

### Makefile (recommended)

```bash
make help
make plan-demo
make apply-demo
make seed
make run-pipeline-demo
```

Quick demo bootstrap:

```bash
# Edit infra/terraform.demo.tfvars and set a unique analytics_bucket_name
make demo-setup
make run-pipeline-demo
```

### Terraform directly

```bash
cd infra
terraform init
terraform fmt -recursive
terraform validate
terraform plan -var-file=terraform.demo.tfvars
terraform apply -var-file=terraform.demo.tfvars
```

Destroy when finished with a sandbox:

```bash
make destroy-demo
```

## Configure terraform.tfvars

Copy [`infra/terraform.tfvars.example`](infra/terraform.tfvars.example) or start from:

- **Demo/testing**: [`infra/terraform.demo.tfvars`](infra/terraform.demo.tfvars)
- **Production**: [`infra/terraform.prod.tfvars`](infra/terraform.prod.tfvars)

Minimum values to customize:

- `analytics_bucket_name` — must be globally unique
- `aws_region`
- `environment`
- `glue_database_name`
- `athena_workgroup_name`

For production, also set `dynamodb_table_name`, `dynamodb_table_arn`, and optionally `reporting_tables`.

Use `create_sample_tables = true` for the full demo path.

## Deploy in Dev/Test First

1. Set `environment = "dev"`
2. Use a dev-only bucket name
3. Keep `enable_cloudwatch_alarms = false` initially
4. Seed sample data after apply
5. Manually run the Step Functions workflow once
6. Validate Athena tables before connecting Tableau

## Load Seed Data

```bash
cd seed-data
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
python seed_dynamodb_reporting_data.py --environment dev --region us-east-1
```

## Use an Existing DynamoDB Table

1. Set `create_sample_tables = false`
2. Set `create_dynamodb_table = false`
3. Provide `dynamodb_table_name` and `dynamodb_table_arn`
4. Optionally override `reporting_tables` with explicit prefix mappings

## Import an Existing DynamoDB Table into Terraform

Only import if you intentionally want Terraform to manage the table:

```bash
terraform import 'aws_dynamodb_table.custom[0]' my-existing-table
```

For production tables, prefer Mode B and leave the table outside Terraform state.

## Confirm PITR Is Enabled

```bash
aws dynamodb describe-continuous-backups --table-name dev-reporting-orders
```

`PointInTimeRecoveryDescription.PointInTimeRecoveryStatus` must be `ENABLED`.

## How PITR Export Works

`ExportTableToPointInTime` creates a full export snapshot from DynamoDB backups without consuming table read capacity for reporting queries. This project uses `ExportType = FULL_EXPORT` for the initial implementation.

Incremental exports can be added later for larger tables.

## Raw vs Curated Data

- **Raw**: DynamoDB JSON or Ion export files under `raw/dynamodb/`
- **Curated**: Flattened Parquet under `curated/` with `export_date` partitions

Query curated data in Athena and Tableau, not raw exports.

## DynamoDB JSON vs Ion

Default format is `DYNAMODB_JSON`. Ion is supported by DynamoDB export but requires additional Glue reader logic. See TODO comments in `scripts/dynamodb_to_parquet.py`.

## Glue Transformation

The Glue job:

1. Reads export files from `AWSDynamoDB/data/`
2. Flattens typed DynamoDB attributes
3. Applies table-specific schema mappings for the sample dataset
4. Writes partitioned Parquet to the curated prefix

## Schema Customization Guide

Edit `scripts/dynamodb_to_parquet.py`:

1. Add entries to `SCHEMA_MAPPINGS` for each `logical_name`
2. Extend `transform_for_logical_name()` for business rules
3. Re-run `terraform apply` to upload the updated script to S3

Production reporting usually needs explicit schema governance rather than crawler-only discovery.

## Athena Workgroup

Terraform creates a dedicated workgroup with:

- Enforced query result location in `s3://<bucket>/athena-results/`
- Optional bytes scanned cutoff

### Example queries

Preview orders:

```sql
SELECT *
FROM analytics_dev.orders
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.orders)
LIMIT 100;
```

Daily revenue:

```sql
SELECT export_date, SUM(CAST(order_total AS double)) AS revenue
FROM analytics_dev.orders
GROUP BY export_date
ORDER BY export_date DESC;
```

Latest reporting snapshot:

```sql
SELECT MAX(export_date) AS latest_export_date FROM analytics_dev.orders;
```

Orders by status:

```sql
SELECT order_status, COUNT(*) AS order_count
FROM analytics_dev.orders
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.orders)
GROUP BY order_status;
```

Top products:

```sql
SELECT product_name, SUM(quantity) AS units_sold
FROM analytics_dev.order_items
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.order_items)
GROUP BY product_name
ORDER BY units_sold DESC
LIMIT 10;
```

Payment success rate:

```sql
SELECT
  export_date,
  CAST(SUM(CASE WHEN payment_status = 'succeeded' THEN 1 ELSE 0 END) AS double) / COUNT(*) AS success_rate
FROM analytics_dev.payments
GROUP BY export_date;
```

Revenue by customer segment:

```sql
SELECT c.customer_segment, SUM(CAST(o.order_total AS double)) AS revenue
FROM analytics_dev.orders o
JOIN analytics_dev.customers c ON o.customer_id = c.customer_id
WHERE o.export_date = (SELECT MAX(export_date) FROM analytics_dev.orders)
GROUP BY c.customer_segment;
```

## Tableau Setup

Tableau should connect to Amazon Athena, not DynamoDB.

1. Install the Amazon Athena JDBC driver if Tableau Desktop requires it
2. Open Tableau and choose the Amazon Athena connector
3. Enter the AWS region
4. Select the Athena workgroup created by Terraform
5. Use the S3 staging directory: `s3://<analytics-bucket>/athena-results/`
6. Authenticate with IAM user, IAM role, SSO, or your Tableau Server auth method
7. Select the Glue database created by Terraform
8. Use curated tables only: `customers`, `products`, `orders`, `order_items`, `payments`, `inventory_events`
9. Prefer extracts for dashboards that do not need live queries
10. Schedule extract refreshes after the daily AWS pipeline completes

### Recommended relationships

- `orders.customer_id` = `customers.customer_id`
- `order_items.order_id` = `orders.order_id`
- `order_items.product_id` = `products.product_id`
- `payments.order_id` = `orders.order_id`
- `inventory_events.product_id` = `products.product_id`

### Starter dashboards

1. **Executive Sales Overview** — revenue, orders, AOV, revenue by day/state
2. **Product Performance** — top products, category revenue, margin estimate
3. **Payment Health** — success rate, failed payments, revenue by method
4. **Customer Insights** — revenue by segment, orders by city/state, signups
5. **Inventory Movement** — changes by product, restocks by warehouse

## Tableau IAM Permissions

Attach the output `tableau_policy_arn` to a Tableau IAM user or role.

- Read curated S3 data and Glue catalog metadata
- Run Athena queries in the configured workgroup
- Read/write only the Athena results prefix
- No write access to raw or curated reporting data

If `create_tableau_iam_user = true`, create access keys outside Terraform or through a secure internal process. This project does not output secret access keys.

## Automated Daily Operations

After `terraform apply`, AWS runs the pipeline automatically:

1. EventBridge Scheduler starts Step Functions
2. Step Functions exports each configured DynamoDB table
3. Glue transforms each export to Parquet
4. Glue Crawlers register or update Athena tables
5. Tableau reads curated Athena tables

### Operational checks

- Verify the EventBridge schedule is `ENABLED`
- Inspect the latest Step Functions execution
- Review Lambda logs in `/aws/lambda/<project>-<env>-start-export`
- Check DynamoDB export status in the AWS console
- Review Glue job runs and crawler history
- Run a sample Athena query
- Refresh Tableau metadata or extracts

## Manual Testing and Reruns

Manual execution is for validation, troubleshooting, reruns, and backfills only.

### Start from AWS Console

Open Step Functions, select `<project>-<env>-reporting-pipeline`, and start execution with the same JSON payload used by the scheduler. Use `terraform output reporting_tables` and bucket outputs to build input.

### Start from AWS CLI

```bash
aws stepfunctions start-execution \
  --state-machine-arn "$(terraform output -raw step_function_arn)" \
  --input "$(aws scheduler get-schedule --name "$(terraform output -raw eventbridge_schedule_name)" --query 'Target.Input' --output text)"
```

### Rerun safely

Each run writes raw exports under a unique `execution_id`. Curated output uses `export_date` partitions. Re-running the same day overwrites that day's curated partition for a table, which is usually acceptable for daily snapshots but should be documented for your team.

### Run one table

Provide a `reporting_tables` array with a single table in the Step Functions input.

## Troubleshooting

| Issue | Likely cause | Fix |
|-------|--------------|-----|
| Export fails immediately | PITR disabled | Enable PITR on the source table |
| Access denied on export | Lambda IAM too narrow | Verify table ARNs in `iam-lambda.tf` |
| S3/KMS errors | Bucket policy or KMS key mismatch | Confirm bucket name and encryption settings |
| Glue cannot read raw files | Wrong raw path or incomplete export | Check export status and `AWSDynamoDB/data/` path |
| Glue schema errors | Nested/inconsistent DynamoDB items | Customize `SCHEMA_MAPPINGS` |
| Unexpected Athena columns | Crawler inferred schema | Prefer explicit Glue tables in production |
| No partitions in Athena | Crawler not run or partition mismatch | Run crawler and query `export_date` |
| Tableau cannot connect | Driver, region, or auth issue | Verify JDBC driver, workgroup, and IAM policy |
| Tableau sees no tables | Glue database not selected or crawler pending | Confirm database and crawler run |
| Athena results permission denied | Missing `athena-results` S3 permissions | Attach `tableau_policy_arn` |
| Expensive queries | No partition filter | Filter on `export_date` |
| Seed script table missing | Terraform not applied | Run `terraform apply` with sample tables enabled |
| Seed script auth failure | Wrong profile/region | Pass `--profile` and `--region` |
| Seed write denied | Missing `BatchWriteItem` | Update IAM permissions |

## Cost Considerations

Main cost drivers:

- DynamoDB export to S3
- S3 storage and requests
- Glue worker runtime
- Athena bytes scanned
- Tableau live queries against Athena
- CloudWatch logs
- Step Functions transitions
- Lambda invocations
- DynamoDB writes from the seed script

Cost tips:

- Use Parquet and partition filters
- Use Tableau extracts for frequent dashboards
- Apply S3 lifecycle policies
- Avoid querying raw JSON exports
- Avoid broad `SELECT *` in Tableau
- Use Athena workgroup scan limits
- Keep demo seed data small unless testing scale

## Security Considerations

- Least-privilege IAM per service
- No `AmazonAthenaFullAccess`
- Tableau has read-only access to curated data
- S3 public access blocked
- SSE-S3 enabled by default
- No credentials or account IDs hardcoded in Terraform

## Production Hardening Recommendations

- Use SSE-KMS with a customer-managed KMS key
- Add CloudWatch alarms and SNS notifications
- Add Step Functions failure notifications
- Use AWS Lake Formation for fine-grained access
- Replace crawlers with explicit Glue catalog tables
- Add incremental exports for large tables
- Consider Apache Iceberg for upserts and merges
- Add data quality checks and schema evolution controls
- Separate raw and curated buckets or accounts if required
- Add CI/CD for Terraform
- Use remote Terraform state with S3 and locking
- Avoid managing Tableau access keys in Terraform state
- Use IAM Identity Center or role-based auth for Tableau Server

## Incremental Exports and Iceberg

This initial implementation uses full exports. For larger tables, add incremental `ExportTableToPointInTime` runs and merge logic. For upsert-style reporting, evaluate Apache Iceberg on curated tables.

## Project Structure

```
.
├── Makefile
├── README.md
├── infra/
│   ├── terraform.demo.tfvars
│   ├── terraform.prod.tfvars
│   └── *.tf
├── scripts/
├── state-machines/
└── seed-data/
```

## Outputs

After apply, inspect:

```bash
terraform output
```

Key outputs include bucket name, Glue database, Athena workgroup, Step Functions ARN, schedule name, reporting table list, and Tableau policy ARN.

---

<details>
<summary>AWS Athena + Tableau connection details</summary>

### 1) Prerequisites from this project

Run these first so Athena has tables and the IAM policy is current:

```bash
make apply-demo
make run-pipeline-demo
make catalog-status
make tableau-connect
```

Expected from `make tableau-connect`:

- Region: `us-east-1`
- Workgroup: `tableau-reporting-dev`
- Database: `analytics_dev`
- Staging dir: `s3://<analytics-bucket>/athena-results/`
- IAM user (default): `tableau-athena-dev`

Create an access key for Tableau auth:

```bash
aws iam create-access-key --user-name tableau-athena-dev
```

Save the returned `AccessKeyId` and `SecretAccessKey` immediately.

### 2) Install the correct Athena JDBC driver (Tableau Desktop)

For this project, use the Athena JDBC **2.x with AWS SDK included** build.
This avoids `com/amazonaws/auth/AWSCredentialsProvider` class errors that occur with the no-SDK jar.

macOS driver folder:

```bash
~/Library/Tableau/Drivers
```

Download:

```bash
mkdir -p ~/Library/Tableau/Drivers
curl -fL "https://downloads.athena.us-east-1.amazonaws.com/drivers/JDBC/SimbaAthenaJDBC-2.2.4.1000/AthenaJDBC42-2.2.4.1000.jar" \
  -o ~/Library/Tableau/Drivers/AthenaJDBC42-2.2.4.1000.jar
```

Important:

- Keep only one Athena JDBC jar in the Tableau driver folder.
- Remove older/conflicting Athena jars (for example `AthenaJDBC42-2.2.4.1001.jar`).

### 3) Add `athena.properties` (recommended for stable Tableau behavior)

Create:

```bash
~/Documents/My Tableau Repository/Datasources/athena.properties
```

Contents:

```properties
Region=us-east-1
AwsRegion=us-east-1
WorkGroup=tableau-reporting-dev
Workgroup=tableau-reporting-dev
OutputLocation=s3://<analytics-bucket>/athena-results/
S3OutputLocation=s3://<analytics-bucket>/athena-results/
UseResultsetStreaming=0
LogLevel=6
LogPath=/tmp
UseAwsLogger=1
MetadataRetrievalMethod=ProxyAPI
```

Replace `<analytics-bucket>` with your actual bucket from `make tableau-connect`.

### 4) Tableau Athena connector form values

Open Tableau -> **Connect** -> **Amazon Athena**, then fill:

| Field | Value |
|-------|-------|
| Server | `athena.us-east-1.amazonaws.com` |
| Port | `443` |
| S3 Staging Directory | `s3://<analytics-bucket>/athena-results/` |
| Authentication | Username and Password |
| Access Key ID | `AccessKeyId` from `aws iam create-access-key` |
| Secret Access Key | matching `SecretAccessKey` |

After sign-in:

- Catalog: `AwsDataCatalog`
- Database/Schema: `analytics_dev`
- Use curated tables: `customers`, `products`, `orders`, `order_items`, `payments`, `inventory_events`

### 5) Restart requirement

After changing JDBC jar files or `athena.properties`, fully quit Tableau and reopen it.

### 6) Known error mapping

- `Required Connection Key(s): AwsRegion`  
  -> Region properties were not loaded. Verify `athena.properties` path and restart Tableau.
- `com/amazonaws/auth/AWSCredentialsProvider`  
  -> Wrong Athena jar (usually no-SDK build). Use `AthenaJDBC42-2.2.4.1000.jar`.
- `Unable to connect ... access privileges`  
  -> Recreate access key, verify IAM policy attachment, and confirm workgroup/db values from `make tableau-connect`.

### 7) Optional local checks (macOS)

Test outbound connectivity:

```bash
nc -vz athena.us-east-1.amazonaws.com 443
nc -vz athena.us-east-1.amazonaws.com 444
```

If logs are enabled, inspect:

```bash
ls -1 /tmp | grep AthenaJDBC
```

</details>

---

<details>
<summary>Architecture diagram</summary>



</details>