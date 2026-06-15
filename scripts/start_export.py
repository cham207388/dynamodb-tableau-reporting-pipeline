"""
Start a DynamoDB PITR export to S3 for one reporting table.

Invoked by Step Functions with a payload containing table metadata and
pipeline context (s3_bucket, export_format, execution_id).
"""

from __future__ import annotations

import json
import logging
import os
import re
from datetime import datetime, timezone
from typing import Any

import boto3
from botocore.exceptions import ClientError

LOG_LEVEL = os.environ.get("LOG_LEVEL", "INFO")
DEFAULT_EXPORT_FORMAT = os.environ.get("EXPORT_FORMAT", "DYNAMODB_JSON")
DEFAULT_S3_BUCKET = os.environ.get("DEFAULT_S3_BUCKET", "")

logger = logging.getLogger()
logger.setLevel(LOG_LEVEL)

dynamodb = boto3.client("dynamodb")


def _utc_today() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%d")


def _sanitize_execution_id(execution_id: str) -> str:
    return re.sub(r"[^A-Za-z0-9\-_]", "-", execution_id)


def _export_id_from_arn(export_arn: str) -> str:
    return export_arn.rsplit("/", 1)[-1]


def _raw_data_s3_path(raw_s3_path: str, export_arn: str) -> str:
    """DynamoDB writes export files under AWSDynamoDB/{export-id}/data/."""
    export_id = _export_id_from_arn(export_arn)
    return f"{raw_s3_path.rstrip('/')}/AWSDynamoDB/{export_id}/data/"


def _build_paths(
    raw_prefix: str,
    curated_prefix: str,
    export_date: str,
    execution_id: str,
    bucket: str,
) -> tuple[str, str, str, str]:
    raw_s3_prefix = f"{raw_prefix}/export_date={export_date}/execution_id={execution_id}"
    curated_s3_prefix = f"{curated_prefix}/export_date={export_date}"
    raw_s3_path = f"s3://{bucket}/{raw_s3_prefix}/"
    curated_s3_path = f"s3://{bucket}/{curated_s3_prefix}/"
    return raw_s3_prefix, curated_s3_prefix, raw_s3_path, curated_s3_path


def handler(event: dict[str, Any], context: Any) -> dict[str, Any]:
    logger.info("Received event: %s", json.dumps(event))

    table = event.get("table") or event
    logical_name = table["logical_name"]
    table_name = table["table_name"]
    table_arn = table["table_arn"]
    raw_prefix = table.get("raw_prefix") or f"raw/dynamodb/{logical_name}"
    curated_prefix = table.get("curated_prefix") or f"curated/{logical_name}"

    s3_bucket = event.get("s3_bucket") or DEFAULT_S3_BUCKET
    if not s3_bucket:
        raise ValueError("s3_bucket is required in the event or DEFAULT_S3_BUCKET environment variable")

    export_format = event.get("export_format") or DEFAULT_EXPORT_FORMAT
    export_date = event.get("export_date") or _utc_today()

    execution_id = event.get("execution_id")
    if not execution_id and context is not None:
        execution_id = getattr(context, "aws_request_id", None)
    if not execution_id:
        execution_id = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    execution_id = _sanitize_execution_id(str(execution_id))
    # Keep the S3 prefix short; full Step Functions execution ARNs are unnecessarily long.
    if len(execution_id) > 128:
        execution_id = execution_id[-128:]

    raw_s3_prefix, curated_s3_prefix, raw_s3_path, curated_s3_path = _build_paths(
        raw_prefix, curated_prefix, export_date, execution_id, s3_bucket
    )

    export_kwargs = {
        "TableArn": table_arn,
        "S3Bucket": s3_bucket,
        "S3Prefix": raw_s3_prefix,
        "ExportFormat": export_format,
        "ExportType": "FULL_EXPORT",
        "S3SseAlgorithm": "AES256",
    }

    logger.info(
        "Starting DynamoDB export",
        extra={
            "logical_name": logical_name,
            "table_name": table_name,
            "table_arn": table_arn,
            "s3_bucket": s3_bucket,
            "raw_s3_path": raw_s3_path,
            "export_format": export_format,
            "export_date": export_date,
        },
    )

    try:
        response = dynamodb.export_table_to_point_in_time(**export_kwargs)
    except ClientError as exc:
        error = exc.response.get("Error", {})
        error_code = error.get("Code", "Unknown")
        error_message = error.get("Message", str(exc))
        logger.exception("Failed to start DynamoDB export for %s", table_name)
        raise RuntimeError(
            f"Failed to start export for {table_name}: {error_code} - {error_message}"
        ) from exc

    export_description = response.get("ExportDescription", {})
    export_arn = export_description.get("ExportArn")
    if not export_arn:
        raise RuntimeError(
            f"DynamoDB export started for {table_name} but ExportArn was not returned"
        )

    result = {
        "export_arn": export_arn,
        "export_id": _export_id_from_arn(export_arn),
        "logical_name": logical_name,
        "table_name": table_name,
        "table_arn": table_arn,
        "s3_bucket": s3_bucket,
        "raw_prefix": raw_s3_prefix,
        "raw_s3_path": raw_s3_path,
        "raw_data_s3_path": _raw_data_s3_path(raw_s3_path, export_arn),
        "curated_prefix": curated_s3_prefix,
        "curated_s3_path": curated_s3_path,
        "export_date": export_date,
        "export_format": export_format,
        "glue_database_name": event.get("glue_database_name"),
        "status": export_description.get("ExportStatus", "IN_PROGRESS"),
    }

    logger.info("Export started: %s", json.dumps(result))
    return result
