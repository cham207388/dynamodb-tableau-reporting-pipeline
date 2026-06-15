"""
Check the status of a DynamoDB export and return metadata for downstream Glue ETL.

Invoked by Step Functions during the export polling loop.
"""

from __future__ import annotations

import json
import logging
import os
from typing import Any

import boto3
from botocore.exceptions import ClientError

LOG_LEVEL = os.environ.get("LOG_LEVEL", "INFO")

logger = logging.getLogger()
logger.setLevel(LOG_LEVEL)

dynamodb = boto3.client("dynamodb")


def handler(event: dict[str, Any], context: Any) -> dict[str, Any]:
    logger.info("Received event: %s", json.dumps(event))

    export_arn = event.get("export_arn")
    if not export_arn:
        raise ValueError("export_arn is required")

    try:
        response = dynamodb.describe_export(ExportArn=export_arn)
    except ClientError as exc:
        logger.exception("Failed to describe export %s", export_arn)
        raise RuntimeError(f"Failed to describe export: {export_arn}") from exc

    export_description = response.get("ExportDescription", {})
    status = export_description.get("ExportStatus", "UNKNOWN")
    failure_code = export_description.get("FailureCode")
    failure_message = export_description.get("FailureMessage")

    result = {
        "export_arn": export_arn,
        "status": status,
        "failure_code": failure_code,
        "failure_message": failure_message,
        "logical_name": event.get("logical_name"),
        "table_name": event.get("table_name"),
        "table_arn": event.get("table_arn"),
        "s3_bucket": event.get("s3_bucket"),
        "raw_prefix": event.get("raw_prefix"),
        "raw_s3_path": event.get("raw_s3_path"),
        "curated_prefix": event.get("curated_prefix"),
        "curated_s3_path": event.get("curated_s3_path"),
        "export_date": event.get("export_date"),
        "export_format": event.get("export_format"),
        "glue_database_name": event.get("glue_database_name"),
        "export_time": export_description.get("ExportTime"),
        "item_count": export_description.get("ItemCount"),
        "billed_size_bytes": export_description.get("BilledSizeBytes"),
    }

    logger.info("Export status for %s: %s", export_arn, status)

    if status == "FAILED":
        reason = failure_message or failure_code or "Unknown export failure"
        raise RuntimeError(f"DynamoDB export failed: {reason}")

    return result
