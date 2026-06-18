# Demo Commands

Step-by-step commands to run the demo end-to-end. Run these from the **project root**.

For sample Athena SQL, see [infra/athena-queries.md](infra/athena-queries.md).

## Prerequisites

- Terraform >= 1.14
- AWS CLI configured (`aws sts get-caller-identity` works)
- Python 3.10+
- `make`

Optional (if not using the default profile/region):

```bash
export AWS_PROFILE=your-profile
export AWS_REGION=us-east-1
```

---

## Fresh start (destroy and redeploy)

Use this when you want a clean slate:

```bash
make destroy-demo
make apply-demo
make seed
make run-pipeline-demo
```

If destroy fails with **BucketNotEmpty** or **Athena WorkGroup is not empty**, run:

```bash
make destroy-demo
```

`destroy-demo` automatically applies `force_destroy` on the S3 bucket and Athena workgroup, empties the bucket, then destroys the stack.

Manual fallback:

```bash
make prepare-destroy-demo
make empty-demo-bucket
make destroy-demo
```

Or force-empty the bucket only:

```bash
aws s3 rb s3://dynamodb-tableau-reporting-demo-dev --force
make destroy-demo
```

> Demo tfvars already set `analytics_bucket_force_destroy = true` and disable S3 versioning for easier teardown.

---

## 1. Configure

Edit `infra/terraform.demo.tfvars` and set a **globally unique** bucket name if needed:

```hcl
analytics_bucket_name = "your-unique-demo-bucket-name"
```

---

## 2. Initialize Terraform

Run once before your first plan/apply (or after cloning the repo):

```bash
make init
```

> `make plan-demo` and `make apply-demo` also run `init` automatically.

---

## 3. Validate locally (optional)

```bash
make test
```

---

## 4. Deploy infrastructure

```bash
make plan-demo
make apply-demo
```

Or deploy + seed in one step:

```bash
make demo-setup
```

---

## 5. Load sample data

Skip if you already ran `make demo-setup`.

```bash
make check-demo-tables
make seed
```

Smaller dataset for quicker runs:

```bash
make seed-small
```

---

## 6. Run the pipeline once

```bash
make run-pipeline-demo
```

This starts **one** Step Functions execution that processes **all six tables sequentially** (export → Glue ETL → crawler per table).

**Expect ~45–75 minutes** for the full run (export polling is 300s per check; six tables run one at a time).

Monitor from the terminal:

```bash
make pipeline-status   # Step Functions: RUNNING / SUCCEEDED / FAILED
make glue-status       # Glue ETL job runs and errors
make lambda-logs       # Export Lambda logs
```

Or in the AWS Console:

- **Step Functions** → `dynamodb-tableau-reporting-dev-reporting-pipeline`
- **Glue** → ETL job runs
- **Glue** → Crawlers

---

## 7. Verify Glue catalog (before Athena)

Athena reads tables from the Glue Data Catalog. Parquet in S3 alone is not enough.

```bash
make catalog-status
```

You should see **6 tables** (`customers`, `products`, `orders`, `order_items`, `payments`, `inventory_events`) and crawlers with `LastCrawl` = `SUCCEEDED`.

If tables are missing after the pipeline succeeds:

```bash
make run-crawlers
# wait ~1–2 minutes
make catalog-status
```

---

## 8. Query in Athena

1. Open **Amazon Athena** → Query editor.
2. Select workgroup **`tableau-reporting-dev`** (not `primary` — this avoids the “set up query result location” banner).
3. Select database **`analytics_dev`**.
4. Confirm six tables appear in the left panel.

First query:

```sql
SELECT *
FROM customers
WHERE export_date = (SELECT MAX(export_date) FROM customers)
LIMIT 10;
```

Click **Run**. You should see rows returned.

More queries: [infra/athena-queries.md](infra/athena-queries.md)

```bash
make output-demo   # bucket name, workgroup, database, etc.
```

---

## 9. Connect Tableau

### Commands (run in order)

From the project root:

```bash
make apply-demo
make run-pipeline-demo          # wait for SUCCEEDED
make catalog-status             # confirm 6 tables
make tableau-connect            # print connection settings
```

While `run-pipeline-demo` is running, check progress with `make pipeline-status` (~45–75 minutes for all six tables).

If you have not loaded data yet, run `make seed` before `make run-pipeline-demo`.

### Create IAM access keys for Tableau (one time)

```bash
aws iam create-access-key --user-name tableau-athena-dev
```

Save **AccessKeyId** and **SecretAccessKey** — the secret is shown only once.

### Tableau Desktop settings

1. Open Tableau → **Connect** → **Amazon Athena**
2. Enter:

| Field | Value |
|-------|--------|
| Server | `athena.us-east-1.amazonaws.com` |
| Access Key / Secret | from `create-access-key` above |
| S3 Staging Directory | `s3://dynamodb-tableau-reporting-demo-dev/athena-results/` |
| Database / Schema | `analytics_dev` |

1. Sign in and select tables: `customers`, `products`, `orders`, `order_items`, `payments`, `inventory_events`
2. For live connections, filter on `export_date` in custom SQL or use latest partition logic from [infra/athena-queries.md](infra/athena-queries.md)

> If your Tableau version still has a separate **Workgroup** field, set it to `tableau-reporting-dev` and keep Server as `athena.us-east-1.amazonaws.com`.

> **Note:** Use the dedicated `tableau-athena-dev` IAM user — not your admin AWS profile — so Tableau only has read access to curated data and Athena results.

If you prefer your own IAM user instead, set `create_tableau_iam_user = false` in tfvars and attach `tableau_policy_arn` from `make output-demo`.

---

## Quick reference

| Step | Command |
|------|---------|
| Init | `make init` |
| Plan | `make plan-demo` |
| Deploy | `make apply-demo` |
| Deploy + seed | `make demo-setup` |
| Seed only | `make seed` |
| Run pipeline | `make run-pipeline-demo` |
| Pipeline status | `make pipeline-status` |
| Glue job status | `make glue-status` |
| Glue logs | `make glue-logs` |
| Catalog + crawlers | `make catalog-status` |
| Re-run crawlers | `make run-crawlers` |
| Show outputs | `make output-demo` |
| Tableau connection info | `make tableau-connect` |
| Tear down | `make destroy-demo` |
| Prepare tear down only | `make prepare-destroy-demo` |

---

## Tear down

```bash
make destroy-demo
```

If the S3 bucket fails to delete, see **Fresh start** above.

---

## Troubleshooting

| Problem | Fix |
|---------|-----|
| Bucket name already taken | Choose a different `analytics_bucket_name` in `terraform.demo.tfvars` |
| Destroy: BucketNotEmpty | `make destroy-demo` (runs prepare + empty automatically) |
| Destroy: Athena workgroup not empty | `make destroy-demo` (sets `athena_workgroup_force_destroy = true`) |
| Seed fails: table not found | Run `make apply-demo` first |
| Pipeline fails at StartExport | Run `make apply-demo` after pulling latest; verify PITR is enabled |
| Pipeline fails at GlueJobFailed | `make glue-status` for ErrorMessage; `make glue-logs` |
| Step Function still RUNNING | Normal — six tables × export waits; use `make pipeline-status` |
| No Athena tables | `make catalog-status`; then `make run-crawlers` |
| Athena: set up query result location | Switch workgroup to **`tableau-reporting-dev`** |
| Tableau Athena sign-in fails with valid keys | Use Server `athena.us-east-1.amazonaws.com:443;Workgroup=tableau-reporting-dev` and rerun `make apply-demo` to refresh IAM policy |
| Athena: duplicate columns on `export_date` | Re-run pipeline after latest code (`make apply-demo` + `make run-pipeline-demo` + `make run-crawlers`) |
| Wrong AWS account | Set `AWS_PROFILE` before running commands |

See [README.md](README.md) for architecture and production notes.
