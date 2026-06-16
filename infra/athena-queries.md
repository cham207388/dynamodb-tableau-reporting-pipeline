# Athena Query Reference

Sample queries for the DynamoDB → Tableau reporting pipeline. Curated data lives in Parquet under `s3://<bucket>/curated/<table>/export_date=YYYY-MM-DD/`.

## Connection settings

Run `make output-demo` (or `terraform -chdir=infra output`) for your deployed values.

| Setting | Demo default |
|---------|----------------|
| **Database** | `analytics_dev` |
| **Workgroup** | `tableau-reporting-dev` |
| **Results location** | `s3://dynamodb-tableau-reporting-demo-dev/athena-results/` |

In the Athena console: select the workgroup first, then the database.

## Before you query

1. Step Functions execution **Succeeded** for the pipeline run.
2. Glue crawlers finished (tables appear in the catalog).
3. Use **`export_date`** to target the latest snapshot per table.

```bash
make catalog-status    # database, tables, and crawler LastCrawl status
make run-crawlers      # (re)start crawlers if catalog is empty
```

```sql
-- List registered tables
SHOW TABLES IN analytics_dev;
```

```bash
aws glue get-tables --database-name analytics_dev \
  --query 'TableList[*].Name' --output table
```

### `export_date` partitions

Each pipeline run writes one partition per table. Long sequential runs can cross UTC midnight, so tables may have **different** `export_date` values in the same execution. Always filter to the latest partition **per table**:

```sql
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.<table_name>)
```

---

## Smoke tests — preview latest snapshot

### Customers

```sql
SELECT *
FROM analytics_dev.customers
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.customers)
LIMIT 10;
```

### Products

```sql
SELECT product_id, product_name, category, brand, unit_price, active
FROM analytics_dev.products
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.products)
ORDER BY category, product_name
LIMIT 20;
```

### Orders

```sql
SELECT *
FROM analytics_dev.orders
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.orders)
LIMIT 10;
```

### Order items

```sql
SELECT *
FROM analytics_dev.order_items
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.order_items)
LIMIT 10;
```

### Payments

```sql
SELECT *
FROM analytics_dev.payments
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.payments)
LIMIT 10;
```

### Inventory events

```sql
SELECT *
FROM analytics_dev.inventory_events
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.inventory_events)
LIMIT 10;
```

---

## Catalog and partition checks

### Row counts by table (latest partition)

```sql
SELECT 'customers' AS table_name, COUNT(*) AS row_count
FROM analytics_dev.customers
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.customers)

UNION ALL

SELECT 'products', COUNT(*)
FROM analytics_dev.products
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.products)

UNION ALL

SELECT 'orders', COUNT(*)
FROM analytics_dev.orders
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.orders)

UNION ALL

SELECT 'order_items', COUNT(*)
FROM analytics_dev.order_items
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.order_items)

UNION ALL

SELECT 'payments', COUNT(*)
FROM analytics_dev.payments
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.payments)

UNION ALL

SELECT 'inventory_events', COUNT(*)
FROM analytics_dev.inventory_events
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.inventory_events);
```

### All partitions present in S3 (via Athena)

```sql
SELECT export_date, COUNT(*) AS row_count
FROM analytics_dev.orders
GROUP BY export_date
ORDER BY export_date DESC;
```

---

## Reporting queries (Terraform named queries)

These match the saved queries created by `infra/athena.tf`. Names in the console are prefixed with the project/environment, e.g. `dynamodb-tableau-reporting-dev-preview-orders`.

### Preview orders (latest export)

```sql
SELECT *
FROM analytics_dev.orders
WHERE export_date = (
  SELECT MAX(export_date) FROM analytics_dev.orders
)
LIMIT 100;
```

### Daily revenue

```sql
SELECT
  export_date,
  SUM(CAST(order_total AS double)) AS revenue
FROM analytics_dev.orders
GROUP BY export_date
ORDER BY export_date DESC;
```

### Payment success rate

```sql
SELECT
  export_date,
  SUM(CASE WHEN payment_status = 'succeeded' THEN 1 ELSE 0 END) AS succeeded_payments,
  COUNT(*) AS total_payments,
  CAST(SUM(CASE WHEN payment_status = 'succeeded' THEN 1 ELSE 0 END) AS double) / COUNT(*) AS success_rate
FROM analytics_dev.payments
GROUP BY export_date
ORDER BY export_date DESC;
```

---

## Tableau-friendly analytics

Join on `customer_id`, `order_id`, and `product_id`. Filter each subquery to its latest `export_date`.

### Orders with customer details

```sql
SELECT
  o.order_id,
  o.order_date,
  o.order_status,
  o.sales_channel,
  CAST(o.order_total AS double) AS order_total,
  c.first_name,
  c.last_name,
  c.email,
  c.customer_segment,
  c.state AS customer_state
FROM analytics_dev.orders o
JOIN analytics_dev.customers c
  ON o.customer_id = c.customer_id
 AND c.export_date = (SELECT MAX(export_date) FROM analytics_dev.customers)
WHERE o.export_date = (SELECT MAX(export_date) FROM analytics_dev.orders)
LIMIT 100;
```

### Revenue by category (line items)

```sql
SELECT
  oi.category,
  SUM(CAST(oi.line_total AS double)) AS category_revenue,
  SUM(CAST(oi.quantity AS double)) AS units_sold
FROM analytics_dev.order_items oi
WHERE oi.export_date = (SELECT MAX(export_date) FROM analytics_dev.order_items)
GROUP BY oi.category
ORDER BY category_revenue DESC;
```

### Revenue by sales channel

```sql
SELECT
  sales_channel,
  COUNT(*) AS order_count,
  SUM(CAST(order_total AS double)) AS revenue
FROM analytics_dev.orders
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.orders)
GROUP BY sales_channel
ORDER BY revenue DESC;
```

### Top products by revenue

```sql
SELECT
  oi.product_id,
  oi.product_name,
  oi.category,
  SUM(CAST(oi.line_total AS double)) AS revenue,
  SUM(CAST(oi.quantity AS double)) AS units_sold
FROM analytics_dev.order_items oi
WHERE oi.export_date = (SELECT MAX(export_date) FROM analytics_dev.order_items)
GROUP BY oi.product_id, oi.product_name, oi.category
ORDER BY revenue DESC
LIMIT 20;
```

### Payment method breakdown

```sql
SELECT
  payment_method,
  payment_status,
  COUNT(*) AS payment_count,
  SUM(CAST(amount AS double)) AS total_amount
FROM analytics_dev.payments
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.payments)
GROUP BY payment_method, payment_status
ORDER BY payment_method, payment_status;
```

### Inventory movement by warehouse

```sql
SELECT
  warehouse,
  event_type,
  SUM(CAST(quantity_change AS double)) AS net_quantity_change
FROM analytics_dev.inventory_events
WHERE export_date = (SELECT MAX(export_date) FROM analytics_dev.inventory_events)
GROUP BY warehouse, event_type
ORDER BY warehouse, event_type;
```

### Customer segment summary

```sql
SELECT
  c.customer_segment,
  COUNT(DISTINCT c.customer_id) AS customers,
  COUNT(DISTINCT o.order_id) AS orders,
  SUM(CAST(o.order_total AS double)) AS revenue
FROM analytics_dev.customers c
LEFT JOIN analytics_dev.orders o
  ON c.customer_id = o.customer_id
 AND o.export_date = (SELECT MAX(export_date) FROM analytics_dev.orders)
WHERE c.export_date = (SELECT MAX(export_date) FROM analytics_dev.customers)
GROUP BY c.customer_segment
ORDER BY revenue DESC;
```

---

## Run from the AWS CLI

```bash
# Start a query
QUERY_ID=$(aws athena start-query-execution \
  --work-group tableau-reporting-dev \
  --query-execution-context Database=analytics_dev \
  --result-configuration OutputLocation=s3://dynamodb-tableau-reporting-demo-dev/athena-results/ \
  --query-string "SELECT COUNT(*) FROM customers WHERE export_date = (SELECT MAX(export_date) FROM customers)" \
  --query 'QueryExecutionId' --output text)

# Poll until SUCCEEDED
aws athena get-query-execution --query-execution-id "$QUERY_ID" \
  --query 'QueryExecution.Status.State' --output text

# Fetch results (first page)
aws athena get-query-results --query-execution-id "$QUERY_ID"
```

---

## Troubleshooting

| Symptom | Likely cause | What to check |
|---------|----------------|---------------|
| `get-tables` returns empty | Crawlers failed or never ran | `make catalog-status`; then `make run-crawlers` |
| `TABLE_NOT_FOUND` | Crawler not finished or pipeline not run | `make catalog-status` |
| `HIVE_INVALID_METADATA` / duplicate columns | `export_date` in Parquet **and** S3 partition path | Re-run pipeline after ETL fix, then `make run-crawlers` |
| Query returns 0 rows | Wrong `export_date` | `SELECT DISTINCT export_date FROM analytics_dev.<table>` |
| `COLUMN_NOT_FOUND` | Crawler inferred different names | `\d analytics_dev.<table>` or Glue console schema |
| Access denied on results | Missing S3 permissions on `athena-results/` | Attach `tableau_policy_arn` from Terraform output |

---

## Production notes

- Replace `analytics_dev` / `tableau-reporting-dev` with values from `terraform.prod.tfvars`.
- Prefer explicit Glue table definitions over crawler-only discovery in production.
- Cast numeric columns (`double`) explicitly in aggregations; crawlers may map them as `string`.
