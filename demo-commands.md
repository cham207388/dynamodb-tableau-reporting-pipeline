# Demo Commands

Step-by-step commands to run the demo end-to-end. Run these from the project root.

## Prerequisites

- Terraform >= 1.6
- AWS CLI configured (`aws sts get-caller-identity` works)
- Python 3.10+
- `make`

Optional (if not using the default profile/region):

```bash
export AWS_PROFILE=your-profile
export AWS_REGION=us-east-1
```

---

## 1. Configure

Edit `infra/terraform.demo.tfvars` and set a **globally unique** bucket name:

```hcl
analytics_bucket_name = "your-unique-demo-bucket-name"
```

---

## 2. Initialize Terraform

Run once before your first plan/apply (or after cloning the repo):

```bash
make init
```

> Note: `make plan-demo` and `make apply-demo` also run `init` automatically, but running it explicitly is useful on first setup.

---

## 3. Validate locally (optional)

```bash
make test
```

---

## 4. Deploy infrastructure

```bash
make init        # skip if already run
```

```bash
make plan-demo
```

```bash
make apply-demo
```

Or combine deploy + seed in one step (skip to step 5 if you use this):

```bash
make demo-setup
```

---

## 5. Load sample data

Skip if you already ran `make demo-setup`.

```bash
make check-demo-tables
```

```bash
make seed
```

For a smaller dataset:

```bash
make seed-small
```

---

## 6. Run the pipeline once

```bash
make run-pipeline-demo
```

This starts the Step Functions workflow manually. The daily schedule will also run automatically at 7:00 AM UTC.

Monitor progress in the AWS Console:

- **Step Functions** → `dynamodb-tableau-reporting-dev-reporting-pipeline`
- **Glue** → ETL job runs
- **Glue** → Crawlers (if enabled)

---

## 7. Verify outputs

```bash
make output-demo
```

Example Athena query (replace database name if needed):

```sql
SELECT *
FROM analytics_dev.orders
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.orders)
LIMIT 10;
```

Run in the Athena console using workgroup `tableau-reporting-dev`.

---

## 8. Connect Tableau (optional)

1. Open Tableau → **Amazon Athena** connector
2. Region: `us-east-1` (or your configured region)
3. Workgroup: `tableau-reporting-dev`
4. Staging directory: `s3://<your-bucket>/athena-results/`
5. Database: `analytics_dev`
6. Use tables: `customers`, `products`, `orders`, `order_items`, `payments`, `inventory_events`

Attach the IAM policy from `make output-demo` → `tableau_policy_arn` to your Tableau user/role.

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
| Show outputs | `make output-demo` |
| Tear down | `make destroy-demo` |

---

## Tear down

```bash
make destroy-demo
```

---

## Troubleshooting

| Problem | Fix |
|---------|-----|
| Bucket name already taken | Choose a different `analytics_bucket_name` |
| Seed fails: table not found | Run `make apply-demo` first |
| Pipeline fails at StartExport | Missing S3 export permissions | Run `make apply-demo` after pulling latest fixes; verify PITR is enabled |
| No Athena tables | Wait for Glue crawlers to finish after pipeline run |
| Wrong AWS account | Set `AWS_PROFILE` before running commands |

See [README.md](README.md) for full architecture and troubleshooting details.
