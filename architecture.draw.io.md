# DynamoDB to Tableau Reporting Pipeline — Draw.io Architecture Specification

## Purpose and Audience

This document is the **build specification** for a presentation-ready architecture diagram intended for **tech-lead review**. It describes the **currently implemented** serverless pipeline that exports DynamoDB data to S3, transforms it with AWS Glue, registers metadata in the Glue Data Catalog, and exposes curated datasets to Tableau through Amazon Athena.

Use this spec to construct a single draw.io diagram that can be walked through in a 5–10 minute architecture review and exported for slides or documentation.

---

## Scope

| In scope | Out of scope |
|----------|--------------|
| All AWS services provisioned by Terraform in [`infra/`](infra/) | Future enhancements (KMS, SNS, remote Terraform state, incremental exports) |
| Runtime orchestration defined in [`state-machines/reporting-pipeline.asl.json`](state-machines/reporting-pipeline.asl.json) | Tableau dashboard design or extract scheduling |
| External Tableau consumer (Athena connector / JDBC) | CI/CD pipelines, multi-account deployment |
| Optional components clearly marked (Glue Crawler, CloudWatch alarms) | DynamoDB direct query path for reporting |

**Design principle to highlight:** DynamoDB is **never queried for reporting workloads**. Tableau and analysts read curated Parquet via Athena only.

---

## Diagram Overview

```mermaid
flowchart LR
  subgraph external [External]
    TAB[Tableau Desktop/Server]
  end

  subgraph aws [AWS Account]
    subgraph lane1 [Lane 1: Trigger and Orchestration]
      EBS[EventBridge Scheduler]
      SFN[Step Functions Map state]
    end

    subgraph lane2 [Lane 2: Export and Processing]
      L1[Lambda start_export]
      L2[Lambda check_export]
      DDB[(DynamoDB PITR)]
      S3[(S3 Analytics Bucket)]
      GJ[Glue ETL Job]
    end

    subgraph lane3 [Lane 3: Catalog and Query]
      GC[Glue Crawler optional]
      GDC[Glue Data Catalog]
      ATH[Athena Workgroup]
    end

    subgraph lane4 [Lane 4: Observability and Security]
      CW[CloudWatch Logs and Alarms optional]
      IAM[IAM Roles and Tableau Policy]
    end
  end

  EBS -->|daily cron| SFN
  SFN --> L1
  SFN --> L2
  L1 -->|ExportTableToPointInTime| DDB
  DDB -->|service write| S3
  SFN --> GJ
  S3 -->|raw JSON| GJ
  GJ -->|Parquet| S3
  SFN --> GC
  GC --> GDC
  GDC --> ATH
  S3 -->|curated read| ATH
  ATH -->|query results| S3
  TAB -->|JDBC HTTPS| ATH
  L1 --> CW
  L2 --> CW
  GJ --> CW
  SFN --> CW
```

---

## Layout Strategy

Use a **left-to-right flow** with four horizontal lanes inside a single **AWS Account** boundary. Place **Tableau** in a separate **External / Consumer** container on the far right.

### Canvas and Boundaries

| Element | Position | Size guidance |
|---------|----------|---------------|
| Title | Top center | "DynamoDB → Tableau Reporting Pipeline (Current State)" |
| External container | Right side | Tableau + optional IAM user callout |
| AWS Account container | Center, spans full width | All AWS services |
| Lane 1 — Trigger & Orchestration | Top row inside AWS | EventBridge Scheduler, Step Functions |
| Lane 2 — Export & Processing | Second row | DynamoDB, Lambdas, S3 (central), Glue ETL |
| Lane 3 — Catalog & Query | Third row | Glue Crawler, Glue Catalog, Athena |
| Lane 4 — Observability & Security | Bottom strip or right sidebar | CloudWatch, IAM roles (grouped) |

### Placement Rules

1. Place **S3 Analytics Bucket** centrally in Lane 2 — it is the hub connecting export, transform, and query planes.
2. Draw **S3 prefix callouts** inside or adjacent to the bucket icon (see S3 section below).
3. Use a **dashed sub-box** around the Step Functions **Map iterator** showing the per-table loop: `StartExport → Wait → CheckExport → Glue → Crawler (optional)`.
4. Keep line crossings minimal: raw data flows left→center; curated/query flows center→right.
5. Add three **callout notes** (sticky-note style):
   - "DynamoDB not queried for reporting"
   - "Map state processes reporting tables sequentially (MaxConcurrency=1)"
   - "Glue Crawler optional (`enable_glue_crawler`)"

---

## Visual Conventions

### Icons and Styling

| Convention | draw.io implementation |
|------------|------------------------|
| AWS service icons | Use **AWS Architecture Icons** library (2024 or latest). Search by service name. |
| External system | Generic application icon or Tableau logo placeholder; label "Tableau Desktop/Server" |
| Optional components | Dashed border + "(optional)" suffix in label |
| Data flow arrows | Solid arrows, dark gray |
| Control/orchestration arrows | Solid arrows, blue |
| Service-to-service trust (IAM) | Dotted arrows, labeled "assume role" |
| S3 prefixes | Small stacked labels inside bucket or as nested rectangles |
| Boundaries | Rounded rectangle, light fill; AWS account uses `#232F3E` header bar with white text |

### Color Palette (AWS-aligned)

| Layer | Fill color | Use for |
|-------|------------|---------|
| Orchestration | `#FF9900` (AWS orange tint, 20% opacity) | Scheduler, Step Functions |
| Storage | `#569A31` (AWS green tint) | DynamoDB, S3 |
| Compute | `#D45B07` | Lambda, Glue |
| Analytics | `#8C4FFF` (purple tint) | Athena, Glue Catalog |
| External | `#CCCCCC` | Tableau |
| Observability | `#759C3E` | CloudWatch |

### Arrow Label Format

`Source → Destination : <action or protocol>`

Examples:
- `EventBridge Scheduler → Step Functions : StartExecution (daily cron)`
- `DynamoDB → S3 : ExportTableToPointInTime (service write)`
- `Tableau → Athena : JDBC / HTTPS :443`

---

## Component Inventory

Place every component below on the diagram. Use the **draw.io label** column as the node text.

### External Zone

| ID | draw.io label | Type | Notes |
|----|---------------|------|-------|
| EXT-01 | Tableau Desktop/Server | External application | Connects via Amazon Athena connector; Simba Athena JDBC driver |
| EXT-02 | Tableau IAM User (optional) | IAM user | Created when `create_tableau_iam_user = true`; access keys created manually outside Terraform |

### Lane 1 — Trigger and Orchestration

| ID | draw.io label | AWS service | Terraform resource | Notes |
|----|---------------|-------------|-------------------|-------|
| ORCH-01 | EventBridge Scheduler<br>`{env}-daily-reporting` | Amazon EventBridge Scheduler | `aws_scheduler_schedule.daily_reporting` | Default schedule: `cron(0 7 * * ? *)` UTC |
| ORCH-02 | Step Functions<br>`{project}-{env}-reporting-pipeline` | AWS Step Functions | `aws_sfn_state_machine.reporting_pipeline` | Map state over `reporting_tables`; MaxConcurrency=1 |
| ORCH-03 | Map Iterator (per table) | Sub-workflow | ASL `ProcessReportingTables` | Encapsulate inner states in dashed box |

### Lane 2 — Export and Processing

| ID | draw.io label | AWS service | Terraform resource | Notes |
|----|---------------|-------------|-------------------|-------|
| DATA-01 | DynamoDB Tables (PITR enabled) | Amazon DynamoDB | `aws_dynamodb_table.*` or existing table | Demo: 6 sample e-commerce tables; prod: existing table reference |
| DATA-02 | Lambda: start_export<br>`{project}-{env}-start-export` | AWS Lambda | `aws_lambda_function.start_export` | Python 3.12; calls `ExportTableToPointInTime` |
| DATA-03 | Lambda: check_export<br>`{project}-{env}-check-export` | AWS Lambda | `aws_lambda_function.check_export` | Polls `DescribeExport` until COMPLETED/FAILED |
| DATA-04 | S3 Analytics Bucket<br>`{analytics_bucket_name}` | Amazon S3 | `aws_s3_bucket.analytics` | SSE-S3 (AES256), versioning, lifecycle rules, public access blocked |
| PROC-01 | Glue ETL Job<br>`{project}-{env}-dynamodb-to-parquet` | AWS Glue | `aws_glue_job.dynamodb_to_parquet` | Reads DynamoDB JSON → writes Parquet; script at `s3://.../scripts/dynamodb_to_parquet.py` |

### Lane 3 — Catalog and Query

| ID | draw.io label | AWS service | Terraform resource | Notes |
|----|---------------|-------------|-------------------|-------|
| CAT-01 | Glue Crawler (optional)<br>`{project}-{env}-crawler-{table}` | AWS Glue Crawler | `aws_glue_crawler.curated` | One per reporting table when `enable_glue_crawler = true` |
| CAT-02 | Glue Data Catalog<br>`{glue_database_name}` | AWS Glue Data Catalog | `aws_glue_catalog_database.analytics` | Database backing Athena table metadata |
| QRY-01 | Athena Workgroup<br>`{athena_workgroup_name}` | Amazon Athena | `aws_athena_workgroup.reporting` | Enforced result location; 10 GB scan cutoff per query |

### Lane 4 — Observability and Security

| ID | draw.io label | AWS service | Terraform resource | Notes |
|----|---------------|-------------|-------------------|-------|
| OBS-01 | CloudWatch Logs | Amazon CloudWatch Logs | `aws_cloudwatch_log_group.*` | Lambda, Glue job, Step Functions (ERROR level) |
| OBS-02 | CloudWatch Alarms (optional) | Amazon CloudWatch Alarms | `aws_cloudwatch_metric_alarm.*` | Lambda errors, SFN failures, Glue failures; off by default |
| SEC-01 | IAM: scheduler role | AWS IAM | `aws_iam_role.scheduler` | `states:StartExecution` on state machine |
| SEC-02 | IAM: step-functions role | AWS IAM | `aws_iam_role.step_functions` | Lambda invoke, Glue start/get, crawler start |
| SEC-03 | IAM: lambda-export role | AWS IAM | `aws_iam_role.lambda_export` | DynamoDB export APIs, S3 write to raw prefix |
| SEC-04 | IAM: glue role | AWS IAM | `aws_iam_role.glue` | S3 read/write, Glue catalog CRUD |
| SEC-05 | IAM: tableau-athena policy | AWS IAM Policy | `aws_iam_policy.tableau_athena` | Read-only curated + Athena results; no raw/curated write |

### S3 Prefix Detail (nested inside DATA-04)

Draw as stacked sub-labels or a table attached to the bucket icon:

| Prefix | Purpose | Lifecycle (default) |
|--------|---------|---------------------|
| `raw/dynamodb/<table>/export_date=YYYY-MM-DD/execution_id=<id>/` | Raw DynamoDB JSON exports (PITR) | Expires after 30 days |
| `curated/<table>/export_date=YYYY-MM-DD/` | Curated Parquet for Athena/Tableau | Retained |
| `athena-results/` | Athena query output (enforced by workgroup) | Expires after 7 days |
| `glue-temp/` | Glue scratch space | Expires after 7 days |
| `scripts/` | Glue ETL script (`dynamodb_to_parquet.py`) | Retained |
| `lambda-artifacts/` | Reserved for future Lambda packaging | Retained |

### Sample DynamoDB Tables (demo mode callout)

Optional info box when presenting demo architecture:

| Logical name | Physical table pattern |
|--------------|------------------------|
| customers | `{env}-reporting-customers` |
| products | `{env}-reporting-products` |
| orders | `{env}-reporting-orders` |
| order_items | `{env}-reporting-order-items` |
| payments | `{env}-reporting-payments` |
| inventory_events | `{env}-reporting-inventory-events` |

---

## Connection Inventory

Draw every connection below as a labeled arrow. Order matches the primary data and control flow.

### Scheduled Pipeline (Control Flow)

| # | Source | Destination | Label | Protocol / API |
|---|--------|-------------|-------|----------------|
| C-01 | EventBridge Scheduler | Step Functions | `StartExecution` (daily) | IAM role: scheduler → `states:StartExecution` |
| C-02 | Step Functions (Map) | Lambda start_export | `invoke` (per table) | Sync Lambda invoke |
| C-03 | Step Functions | Wait state | `export_polling_seconds` (default 300s) | Internal |
| C-04 | Step Functions (Map) | Lambda check_export | `invoke` (poll loop) | Sync Lambda invoke; retries on Lambda service errors |
| C-05 | Step Functions (Map) | Glue ETL Job | `glue:startJobRun` | AWS SDK integration |
| C-06 | Step Functions | Wait state | `60s` (Glue poll) | Internal |
| C-07 | Step Functions (Map) | Glue ETL Job | `glue:getJobRun` | Poll until SUCCEEDED/FAILED |
| C-08 | Step Functions (Map) | Glue Crawler (optional) | `glue:startCrawler` | Only when `enable_glue_crawler = true`; failures caught → TableSucceeded |

### Data Flow

| # | Source | Destination | Label | Protocol / API |
|---|--------|-------------|-------|----------------|
| D-01 | Lambda start_export | DynamoDB | `ExportTableToPointInTime` | FULL_EXPORT, DYNAMODB_JSON, SSE-S3 |
| D-02 | DynamoDB service | S3 (`raw/dynamodb/`) | Native export write | `dynamodb.amazonaws.com` bucket policy principal |
| D-03 | Glue ETL Job | S3 (`raw/dynamodb/`) | Read raw JSON | S3 GetObject |
| D-04 | Glue ETL Job | S3 (`curated/`) | Write Parquet (overwrite) | S3 PutObject |
| D-05 | Glue ETL Job | S3 (`glue-temp/`) | Scratch / TempDir | S3 read/write |
| D-06 | Glue ETL Job | S3 (`scripts/`) | Read ETL script | S3 GetObject at apply time |
| D-07 | Glue Crawler (optional) | S3 (`curated/`) | Infer schema / partitions | S3 List/Get |
| D-08 | Glue Crawler (optional) | Glue Data Catalog | Register/update tables | Glue API |
| D-09 | Athena Workgroup | Glue Data Catalog | Resolve table metadata | `AwsDataCatalog` |
| D-10 | Athena Workgroup | S3 (`curated/`) | Read Parquet at query time | S3 GetObject (via engine) |
| D-11 | Athena Workgroup | S3 (`athena-results/`) | Write query results | Enforced output location |

### Consumer Flow (Reporting)

| # | Source | Destination | Label | Protocol / API |
|---|--------|-------------|-------|----------------|
| R-01 | Tableau | Athena Workgroup | SQL queries | JDBC HTTPS to `athena.<region>.amazonaws.com:443` |
| R-02 | Tableau IAM User | Athena Workgroup | Authenticated access | IAM access keys or SSO (environment-specific) |
| R-03 | Tableau IAM User | Glue Data Catalog | Read metadata | `glue:Get*` APIs |
| R-04 | Tableau IAM User | S3 (`curated/`) | Read data (via Athena) | `s3:GetObject` on curated prefix only |
| R-05 | Tableau IAM User | S3 (`athena-results/`) | Read/write query staging | `s3:GetObject`, `s3:PutObject` |

### Observability (Dotted / Secondary Arrows)

| # | Source | Destination | Label |
|---|--------|-------------|-------|
| O-01 | Lambda start_export | CloudWatch Logs | `/aws/lambda/{prefix}-start-export` |
| O-02 | Lambda check_export | CloudWatch Logs | `/aws/lambda/{prefix}-check-export` |
| O-03 | Glue ETL Job | CloudWatch Logs | `/aws-glue/jobs/{prefix}-dynamodb-to-parquet` |
| O-04 | Step Functions | CloudWatch Logs | ERROR level vended logs |
| O-05 | Lambda / SFN / Glue | CloudWatch Alarms (optional) | Metric thresholds when `enable_cloudwatch_alarms = true` |

### IAM Trust (Dotted Arrows, Optional Sidebar)

| # | Source | Destination | Label |
|---|--------|-------------|-------|
| I-01 | EventBridge Scheduler | IAM scheduler role | `sts:AssumeRole` |
| I-02 | Step Functions | IAM step-functions role | `sts:AssumeRole` |
| I-03 | Lambda functions | IAM lambda-export role | `sts:AssumeRole` |
| I-04 | Glue Job / Crawler | IAM glue role | `sts:AssumeRole` + `AWSGlueServiceRole` |

---

## Step Functions Inner Loop (Detail Box)

Include this as an inset or zoom callout attached to ORCH-02:

```
For each entry in reporting_tables (sequential, MaxConcurrency=1):

  1. StartExport        → Lambda start_export
  2. WaitForExport      → sleep export_polling_seconds
  3. CheckExport        → Lambda check_export
  4. EvaluateExportStatus
       COMPLETED       → StartGlueJob
       IN_PROGRESS     → WaitForExport (loop)
       FAILED          → Fail
  5. StartGlueJob       → glue:startJobRun
  6. WaitForGlueJob     → sleep 60s
  7. GetGlueJobRun      → glue:getJobRun (poll loop)
  8. EvaluateGlueJobStatus
       SUCCEEDED       → StartCrawler (if enabled) or TableSucceeded
       RUNNING/...     → WaitForGlueJob (loop)
       FAILED          → Fail
  9. StartCrawler (optional) → glue:startCrawler
 10. TableSucceeded
```

**Scheduler input payload** (passed from EventBridge Scheduler):

```json
{
  "s3_bucket": "<analytics_bucket_name>",
  "export_format": "DYNAMODB_JSON",
  "glue_database_name": "<glue_database_name>",
  "athena_workgroup_name": "<athena_workgroup_name>",
  "reporting_tables": [ { "logical_name", "table_name", "table_arn", "raw_prefix", "curated_prefix" } ]
}
```

---

## Key Architecture Callouts (for Tech-Lead Narrative)

Use these talking points alongside the diagram:

1. **Reporting isolation:** Tableau never touches DynamoDB. All interactive queries hit Athena over curated Parquet in S3.
2. **Native export, not scan:** DynamoDB PITR `ExportTableToPointInTime` produces full snapshots without consuming table RCU for analytics.
3. **Serverless end-to-end:** No EC2, VPC, or containers. Scheduler → Step Functions → Lambda → Glue → Athena.
4. **Least-privilege Tableau access:** Dedicated IAM policy allows Athena query + read curated + read/write Athena results only. No write to raw or curated reporting data.
5. **Partition strategy:** `export_date=YYYY-MM-DD` is an S3/Glue partition (not a Parquet column) to avoid Athena duplicate-column errors.
6. **Sequential table processing:** Map state runs one table at a time (`MaxConcurrency=1`) — important for runtime and cost planning with multiple tables.
7. **Optional catalog registration:** Glue Crawler can be disabled; when disabled, Step Functions skips directly to `TableSucceeded` after Glue ETL succeeds.

---

## Validation Checklist

Before exporting the diagram, verify each item against the repository.

### Service Coverage

- [ ] EventBridge Scheduler (`infra/eventbridge-scheduler.tf`) is shown as the daily trigger
- [ ] Step Functions state machine with Map state is shown (`infra/step-functions.tf`, `state-machines/reporting-pipeline.asl.json`)
- [ ] Both Lambda functions are present: `start_export`, `check_export` (`infra/lambda.tf`)
- [ ] DynamoDB shown with PITR note (`infra/dynamodb.tf` or external table reference)
- [ ] S3 analytics bucket shown with all six prefix labels (`infra/locals.tf`, `infra/s3.tf`)
- [ ] DynamoDB → S3 service write via bucket policy is shown (`infra/s3.tf`)
- [ ] Glue ETL job shown with script location under `scripts/` (`infra/glue.tf`)
- [ ] Glue Crawler marked **(optional)** (`var.enable_glue_crawler`)
- [ ] Glue Data Catalog database shown (`infra/glue.tf`)
- [ ] Athena workgroup shown with enforced result location (`infra/athena.tf`)
- [ ] Tableau shown as external consumer with JDBC connection to Athena
- [ ] Tableau IAM policy/user shown (`infra/iam-athena-tableau.tf`)
- [ ] CloudWatch Logs shown for Lambda, Glue, Step Functions (`infra/cloudwatch.tf`, `infra/lambda.tf`)
- [ ] CloudWatch Alarms marked **(optional)** (`var.enable_cloudwatch_alarms`)
- [ ] IAM roles grouped: scheduler, step-functions, lambda-export, glue

### Flow Correctness

- [ ] No arrow shows Tableau → DynamoDB
- [ ] Export path: Lambda → DynamoDB API → S3 raw (not Lambda writing export bytes directly)
- [ ] Transform path: Glue reads raw, writes curated Parquet
- [ ] Query path: Tableau → Athena → Glue Catalog metadata + S3 curated data
- [ ] Athena results written to `athena-results/` prefix only
- [ ] Map iterator shows poll loop for export and Glue job status
- [ ] Crawler step is conditional / optional

### Presentation Quality

- [ ] Diagram readable at slide scale (16:9 export, minimum 1920×1080)
- [ ] Optional components use dashed borders
- [ ] Arrow labels visible without overlap
- [ ] Three callout notes present (DynamoDB not queried, Map sequential, Crawler optional)
- [ ] Title and legend included

### Source File Cross-Reference

| Diagram element | Verify in |
|-----------------|-----------|
| Map state flow | `state-machines/reporting-pipeline.asl.json` |
| S3 prefixes | `infra/locals.tf` lines 14–19 |
| Scheduler cron | `infra/eventbridge-scheduler.tf`, `var.export_schedule_expression` |
| Tableau IAM permissions | `infra/iam-athena-tableau.tf` |
| Glue job arguments | ASL `StartGlueJob` state |
| Athena 10 GB cutoff | `infra/athena.tf` |

---

## Export Instructions

### draw.io File

1. Open [draw.io](https://app.diagrams.net/) or the VS Code Draw.io Integration extension.
2. Create a new diagram from this spec; save as `architecture.drawio` in the repository root.
3. Enable **AWS Architecture Icons** shape library (More Shapes → AWS → AWS 2024 or latest).
4. Build lanes and components following the inventory above.
5. Save frequently; link this markdown file in the diagram's description field.

### Presentation Exports

| Format | Settings | Use case |
|--------|----------|----------|
| `.drawio` | Native XML | Editable source; version control |
| `.png` | 1920×1080 or 2560×1440, transparent background off, border 10px | Slides, Confluence |
| `.svg` | Include embed images | Scalable documentation |
| `.pdf` | Fit to 1 page | Print / email attachment |

### Recommended Slide Annotations

When presenting to a tech lead, walk through in this order:

1. **Problem:** Operational data in DynamoDB; reporting must not impact OLTP.
2. **Trigger:** EventBridge Scheduler starts Step Functions daily.
3. **Export loop:** Lambda orchestrates PITR export; DynamoDB writes raw JSON to S3.
4. **Transform:** Glue ETL converts JSON → Parquet in curated prefix.
5. **Catalog:** Glue Crawler (optional) registers tables for Athena.
6. **Consume:** Tableau queries Athena; reads curated Parquet; no DynamoDB access.
7. **Ops:** CloudWatch logs; optional alarms; IAM least privilege throughout.

---

## Python `diagrams` Package Parity Handoff

When creating the companion Python diagram, reuse this spec verbatim to ensure both artifacts match.

### Mapping: Component ID → `diagrams` Node

| Component ID | Suggested `diagrams` class | Module |
|--------------|---------------------------|--------|
| ORCH-01 | `Eventbridge` | `diagrams.aws.integration` |
| ORCH-02 | `StepFunctions` | `diagrams.aws.integration` |
| DATA-01 | `Dynamodb` | `diagrams.aws.database` |
| DATA-02, DATA-03 | `Lambda` | `diagrams.aws.compute` |
| DATA-04 | `S3` | `diagrams.aws.storage` |
| PROC-01 | `Glue` | `diagrams.aws.analytics` |
| CAT-01 | `GlueCrawler` | `diagrams.aws.analytics` |
| CAT-02 | `Glue` (catalog label) | `diagrams.aws.analytics` |
| QRY-01 | `Athena` | `diagrams.aws.analytics` |
| OBS-01, OBS-02 | `Cloudwatch` | `diagrams.aws.management` |
| SEC-* | `IAM` | `diagrams.aws.security` |
| EXT-01 | `Custom` or generic `OnPrem` | `diagrams.onprem.analytics` or `diagrams.custom` |

### Mapping: Connection ID → `diagrams` Edge

Use the Connection Inventory table (C-*, D-*, R-*, O-*, I-*) as the edge list. Example:

```python
# Pseudocode — implement in architecture_diagram.py
scheduler >> Edge(label="StartExecution daily") >> step_functions
step_functions >> Edge(label="invoke") >> start_export
start_export >> Edge(label="ExportTableToPointInTime") >> dynamodb
dynamodb >> Edge(label="PITR export write") >> s3
step_functions >> Edge(label="startJobRun") >> glue_job
glue_job >> Edge(label="read raw / write Parquet") >> s3
glue_crawler >> Edge(label="register tables", style="dashed") >> glue_catalog
glue_catalog >> athena
s3 >> Edge(label="curated Parquet") >> athena
athena >> Edge(label="query results") >> s3
tableau >> Edge(label="JDBC") >> athena
```

### Parity Rules

1. Same component IDs and labels in both diagrams.
2. Optional components rendered with dashed style in both.
3. Same left-to-right layout direction.
4. S3 prefix callouts documented in both (text annotation in Python via `Cluster` labels).
5. Run the Validation Checklist against both artifacts before presentation.

### Suggested Python File Structure

```
architecture_diagram.py    # diagrams entrypoint
requirements-diagram.txt   # diagrams + graphviz dependencies
```

---

## Related Documentation

- Pipeline overview: [`README.md`](README.md)
- Terraform infrastructure: [`infra/`](infra/)
- Step Functions ASL: [`state-machines/reporting-pipeline.asl.json`](state-machines/reporting-pipeline.asl.json)
- ETL script: [`scripts/dynamodb_to_parquet.py`](scripts/dynamodb_to_parquet.py)
- Tableau connection setup: [`README.md`](README.md#tableau-setup)
