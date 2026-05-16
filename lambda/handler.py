import json
import logging
import os
from datetime import datetime, timezone

import boto3

logger = logging.getLogger()
logger.setLevel(logging.INFO)

ENDPOINT_URL = os.environ.get("AWS_ENDPOINT_URL", "http://floci:4566")
REGION = os.environ.get("AWS_DEFAULT_REGION", "us-east-1")
TABLE_NAME = os.environ.get("TABLE_NAME", "processed_files")

_dynamodb = boto3.resource(
    "dynamodb",
    endpoint_url=ENDPOINT_URL,
    region_name=REGION,
    aws_access_key_id=os.environ.get("AWS_ACCESS_KEY_ID", "test"),
    aws_secret_access_key=os.environ.get("AWS_SECRET_ACCESS_KEY", "test"),
)
_table = _dynamodb.Table(TABLE_NAME)


def _record_object(s3_record: dict) -> None:
    bucket = s3_record["s3"]["bucket"]["name"]
    key = s3_record["s3"]["object"]["key"]
    size = int(s3_record["s3"]["object"].get("size", 0))

    logger.info("Processing s3://%s/%s (%d bytes)", bucket, key, size)

    _table.put_item(
        Item={
            "key": key,
            "bucket": bucket,
            "size": size,
            "status": "DONE",
            "processed_at": datetime.now(timezone.utc).isoformat(),
        }
    )
    logger.info("Wrote '%s' to DynamoDB table '%s'", key, TABLE_NAME)


def handler(event, context):
    records = event.get("Records", [])
    processed = 0

    for message in records:
        try:
            body = json.loads(message.get("body", "{}"))
        except json.JSONDecodeError as exc:
            logger.warning("Skipping message with unparseable body: %s", exc)
            continue

        if body.get("Event") == "s3:TestEvent":
            logger.info("Ignoring s3:TestEvent handshake message")
            continue

        for s3_record in body.get("Records", []):
            try:
                _record_object(s3_record)
                processed += 1
            except Exception:
                logger.exception("Failed to process an S3 record")

    logger.info("Batch complete: %d object(s) processed", processed)
    return {"processed": processed}
