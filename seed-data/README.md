# Seed Data for Demo DynamoDB Tables

This folder contains a helper script to load realistic sample data into the Terraform-created DynamoDB tables for end-to-end testing with the reporting pipeline and Tableau.

## Prerequisites

- Terraform deployed with `create_sample_tables = true`
- Python 3.10+
- AWS credentials with `dynamodb:BatchWriteItem` and `dynamodb:DescribeTable`

## Setup

```bash
cd seed-data
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
```

## Dry Run

Generate data without writing to DynamoDB:

```bash
python seed_dynamodb_reporting_data.py \
  --environment dev \
  --region us-east-1 \
  --dry-run
```

## Load Data

```bash
python seed_dynamodb_reporting_data.py \
  --profile your-aws-profile \
  --region us-east-1 \
  --environment dev \
  --customers-count 100 \
  --products-count 50 \
  --orders-count 500 \
  --inventory-events-per-product 5
```

## Verify Item Counts

Use the AWS CLI to verify records were written:

```bash
aws dynamodb scan --table-name dev-reporting-customers --select COUNT --profile your-aws-profile
aws dynamodb scan --table-name dev-reporting-orders --select COUNT --profile your-aws-profile
```

Replace `dev` with your environment prefix.

## Troubleshooting

### Table does not exist

Deploy Terraform first:

```bash
terraform apply
```

Confirm table names match `<environment>-reporting-*`.

### Wrong AWS profile or region

Pass `--profile` and `--region` explicitly. The script uses your default credential chain when omitted.

### Access denied on BatchWriteItem

Ensure your IAM principal can write to all six sample tables.

### Float type errors

The script uses `Decimal` for numeric DynamoDB attributes. Do not modify monetary fields to Python `float` before writing.
