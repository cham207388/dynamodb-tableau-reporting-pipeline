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

Customize SCHEMA_MAPPINGS for production schemas.
"""

from __future__ import annotations

import json
import sys

from awsglue.context import GlueContext
from awsglue.job import Job
from awsglue.utils import getResolvedOptions
from pyspark.context import SparkContext
from pyspark.sql import DataFrame
from pyspark.sql import functions as F
from pyspark.sql.types import BooleanType, DoubleType, StringType

# TODO: Add ION export support when export_format = ION.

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


def resolve_export_data_path(raw_s3_path: str) -> str:
    """
    Resolve the DynamoDB export data directory.

    Accepts either the export root (s3://.../execution_id=...) or the resolved
    data path (s3://.../AWSDynamoDB/{export-id}/data/).
    """
    path = raw_s3_path.rstrip("/")
    if "/AWSDynamoDB/" in path and path.endswith("/data"):
        return path + "/"
    if "/AWSDynamoDB/" in path and path.endswith("/data/"):
        return path
    return path + "/AWSDynamoDB/*/data/"


def read_dynamodb_json_export(glue_context: GlueContext, raw_s3_path: str) -> DataFrame:
    """Read DynamoDB export JSON files from AWSDynamoDB/{export-id}/data/."""
    data_path = resolve_export_data_path(raw_s3_path)
    dynamic_frame = glue_context.create_dynamic_frame.from_options(
        connection_type="s3",
        connection_options={"paths": [data_path], "recurse": True},
        format="json",
        format_options={"multiline": False},
    )
    return dynamic_frame.toDF()


def typed_dynamodb_attribute(attribute_column: F.Column, type_name: str) -> F.Column:
    """
    Extract a scalar from a DynamoDB typed attribute struct (S/N/BOOL/...).

    Spark validates getField() against the inferred struct schema. DynamoDB exports
    only include the type wrapper present on each attribute (e.g. state uses S, not N),
    so coalescing S/N/BOOL via getField() raises AnalysisException. Serialize the
    attribute struct to JSON and use get_json_object instead.
    """
    attribute_json = F.to_json(attribute_column)

    if type_name == "boolean":
        return F.get_json_object(attribute_json, "$.BOOL").cast(BooleanType())

    if type_name == "double":
        return F.coalesce(
            F.get_json_object(attribute_json, "$.N"),
            F.get_json_object(attribute_json, "$.S"),
        ).cast(DoubleType())

    return F.coalesce(
        F.get_json_object(attribute_json, "$.S"),
        F.get_json_object(attribute_json, "$.N"),
        F.get_json_object(attribute_json, "$.BOOL"),
        F.get_json_object(attribute_json, "$.M"),
        F.get_json_object(attribute_json, "$.L"),
    ).cast(StringType())


def transform_dynamodb_export(df: DataFrame, logical_name: str) -> DataFrame:
    """Map DynamoDB Item attributes to curated reporting columns.

    export_date is encoded in the S3 path (export_date=YYYY-MM-DD/) and registered
    as a Glue partition by the crawler. Do not also write it as a Parquet column
    or Athena fails with duplicate column metadata.
    """
    if "Item" not in df.columns:
        raise ValueError("Expected DynamoDB export records with an Item column")

    if logical_name in SCHEMA_MAPPINGS:
        select_exprs = [
            typed_dynamodb_attribute(F.col("Item").getField(name), type_name).alias(name)
            for name, type_name in SCHEMA_MAPPINGS[logical_name]
        ]
        return df.select(*select_exprs)

    # Generic fallback for custom tables: flatten all discovered Item attributes.
    item_fields = df.schema["Item"].dataType.fieldNames()
    select_exprs = [
        typed_dynamodb_attribute(F.col("Item").getField(field_name), "string").alias(field_name)
        for field_name in item_fields
    ]
    return df.select(*select_exprs)


def main() -> None:
    args = getResolvedOptions(sys.argv, REQUIRED_ARGS)

    sc = SparkContext()
    glue_context = GlueContext(sc)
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
        data_path = resolve_export_data_path(raw_s3_path)
        raise ValueError(f"No DynamoDB export records found under {data_path}")

    curated_df = transform_dynamodb_export(raw_df, logical_name)

    # CURATED_S3_PATH already includes export_date=YYYY-MM-DD; crawler registers it as a partition.
    curated_df.write.mode("overwrite").parquet(curated_s3_path.rstrip("/"))

    print(f"Wrote curated Parquet to {curated_s3_path}")
    job.commit()


if __name__ == "__main__":
    main()
