"""
Glue ETL: transform DynamoDB export files (DYNAMODB_JSON) into curated Parquet.

Job parameters:
  --RAW_S3_PATH
  --CURATED_S3_PATH
  --TABLE_NAME
  --LOGICAL_NAME
  --EXPORT_DATE
  --EXPORT_FORMAT
  --GLUE_DATABASE_NAME

Customize SCHEMA_MAPPINGS and transform_for_logical_name() for production schemas.
"""

from __future__ import annotations

import json
import sys
from typing import Any

from awsglue.context import GlueContext
from awsglue.job import Job
from awsglue.utils import getResolvedOptions
from pyspark.context import SparkContext
from pyspark.sql import DataFrame
from pyspark.sql import functions as F
from pyspark.sql.types import (
    BooleanType,
    DoubleType,
    StringType,
    StructField,
    StructType,
)

# TODO: Add ION export support when export_format = ION.
# DynamoDB ION exports require a different reader; start with DYNAMODB_JSON.

REQUIRED_ARGS = [
    "JOB_NAME",
    "RAW_S3_PATH",
    "CURATED_S3_PATH",
    "TABLE_NAME",
    "LOGICAL_NAME",
    "EXPORT_DATE",
    "EXPORT_FORMAT",
    "GLUE_DATABASE_NAME",
]

SCHEMA_MAPPINGS: dict[str, list[tuple[str, str]]] = {
    "customers": [
        ("customer_id", "string"),
        ("first_name", "string"),
        ("last_name", "string"),
        ("email", "string"),
        ("phone", "string"),
        ("city", "string"),
        ("state", "string"),
        ("country", "string"),
        ("customer_segment", "string"),
        ("signup_date", "string"),
        ("marketing_opt_in", "boolean"),
    ],
    "products": [
        ("product_id", "string"),
        ("product_name", "string"),
        ("category", "string"),
        ("brand", "string"),
        ("unit_price", "double"),
        ("cost", "double"),
        ("active", "boolean"),
    ],
    "orders": [
        ("order_id", "string"),
        ("customer_id", "string"),
        ("order_date", "string"),
        ("order_timestamp", "string"),
        ("order_status", "string"),
        ("sales_channel", "string"),
        ("shipping_city", "string"),
        ("shipping_state", "string"),
        ("subtotal", "double"),
        ("tax", "double"),
        ("shipping_fee", "double"),
        ("discount_amount", "double"),
        ("order_total", "double"),
    ],
    "order_items": [
        ("order_id", "string"),
        ("line_item_id", "string"),
        ("product_id", "string"),
        ("product_name", "string"),
        ("category", "string"),
        ("quantity", "double"),
        ("unit_price", "double"),
        ("line_total", "double"),
    ],
    "payments": [
        ("payment_id", "string"),
        ("order_id", "string"),
        ("payment_date", "string"),
        ("payment_method", "string"),
        ("payment_status", "string"),
        ("amount", "double"),
        ("processor", "string"),
    ],
    "inventory_events": [
        ("product_id", "string"),
        ("event_timestamp", "string"),
        ("event_type", "string"),
        ("quantity_change", "double"),
        ("warehouse", "string"),
        ("reason", "string"),
    ],
}


def _spark_type(type_name: str):
    mapping = {
        "string": StringType(),
        "double": DoubleType(),
        "boolean": BooleanType(),
    }
    return mapping.get(type_name, StringType())


def flatten_dynamodb_attribute(column_name: str):
    """Extract a scalar DynamoDB attribute from typed JSON (S, N, BOOL, NULL, M, L, SS, NS)."""
    col = F.col(column_name)
    return F.coalesce(
        col.getField("S"),
        col.getField("N"),
        F.when(col.getField("BOOL").isNotNull(), col.getField("BOOL").cast("string")),
        F.when(col.getField("M").isNotNull(), F.to_json(col.getField("M"))),
        F.when(col.getField("L").isNotNull(), F.to_json(col.getField("L"))),
        F.when(col.getField("SS").isNotNull(), F.to_json(col.getField("SS"))),
        F.when(col.getField("NS").isNotNull(), F.to_json(col.getField("NS"))),
    )


def read_dynamodb_json_export(glue_context: GlueContext, raw_s3_path: str) -> DataFrame:
    """Read DynamoDB export JSON files from the AWSDynamoDB/data/ path."""
    data_path = raw_s3_path.rstrip("/") + "/AWSDynamoDB/data/"
    return glue_context.spark_session.read.json(data_path)


def flatten_item_columns(df: DataFrame) -> DataFrame:
    """Flatten top-level DynamoDB Item attributes into plain columns."""
    if "Item" not in df.columns:
        raise ValueError("Expected DynamoDB export records with an Item column")

    item_schema = df.schema["Item"].dataType
    if not hasattr(item_schema, "fieldNames"):
        raise ValueError("Unable to infer Item schema from DynamoDB export")

    flattened_exprs = [
        flatten_dynamodb_attribute(f"Item.{field_name}").alias(field_name)
        for field_name in item_schema.fieldNames()
    ]
    return df.select(*flattened_exprs)


def cast_column(column: F.Column, type_name: str) -> F.Column:
    if type_name == "double":
        return column.cast(DoubleType())
    if type_name == "boolean":
        return column.cast(BooleanType())
    return column.cast(StringType())


def transform_for_logical_name(df: DataFrame, logical_name: str, export_date: str) -> DataFrame:
    """
    Apply table-specific schema mapping for the sample dataset.
    Add new logical_name blocks here for production tables.
    """
    if logical_name in SCHEMA_MAPPINGS:
        available_columns = set(df.columns)
        select_exprs = []
        for name, type_name in SCHEMA_MAPPINGS[logical_name]:
            if name in available_columns:
                select_exprs.append(cast_column(F.col(name), type_name).alias(name))
            else:
                select_exprs.append(F.lit(None).cast(_spark_type(type_name)).alias(name))
        select_exprs.append(F.lit(export_date).alias("export_date"))
        return df.select(*select_exprs)

    # Generic fallback: keep all flattened columns and add export_date.
    # Production reporting usually needs explicit schema governance.
    generic_cols = [F.col(c).cast(StringType()).alias(c) for c in df.columns]
    generic_cols.append(F.lit(export_date).alias("export_date"))
    return df.select(*generic_cols)


def main() -> None:
    args = getResolvedOptions(sys.argv, REQUIRED_ARGS)

    sc = SparkContext()
    glue_context = GlueContext(sc)
    spark = glue_context.spark_session
    job = Job(glue_context)
    job.init(args["JOB_NAME"], args)

    export_format = args["EXPORT_FORMAT"]
    if export_format != "DYNAMODB_JSON":
        raise NotImplementedError(
            f"Export format {export_format} is not implemented. Add ION reader support here."
        )

    raw_s3_path = args["RAW_S3_PATH"]
    curated_s3_path = args["CURATED_S3_PATH"]
    logical_name = args["LOGICAL_NAME"]
    export_date = args["EXPORT_DATE"]

    print(
        json.dumps(
            {
                "raw_s3_path": raw_s3_path,
                "curated_s3_path": curated_s3_path,
                "logical_name": logical_name,
                "export_date": export_date,
                "export_format": export_format,
            }
        )
    )

    raw_df = read_dynamodb_json_export(glue_context, raw_s3_path)
    if raw_df.rdd.isEmpty():
        raise ValueError(f"No DynamoDB export records found under {raw_s3_path}AWSDynamoDB/data/")

    flattened_df = flatten_item_columns(raw_df)

    # Add business-specific transformations in transform_for_logical_name().
    curated_df = transform_for_logical_name(flattened_df, logical_name, export_date)

    # CURATED_S3_PATH already includes export_date=YYYY-MM-DD; do not partitionBy again.
    output_path = curated_s3_path.rstrip("/")
    curated_df.write.mode("overwrite").parquet(output_path)

    print(f"Wrote curated Parquet to {curated_s3_path}")
    job.commit()


if __name__ == "__main__":
    main()
