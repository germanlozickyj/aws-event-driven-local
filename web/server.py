"""FastAPI backend for the Floci event-driven demo."""

import os
import re
from decimal import Decimal
from pathlib import Path
from uuid import uuid4

import boto3
from botocore.client import Config
from botocore.exceptions import BotoCoreError, ClientError
from fastapi import FastAPI, HTTPException
from fastapi.responses import FileResponse, JSONResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel


def _load_dotenv() -> None:
    env_path = Path(__file__).resolve().parent.parent / ".env"
    if not env_path.is_file():
        return
    for raw in env_path.read_text().splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        name, _, value = line.partition("=")
        os.environ.setdefault(name.strip(), value.strip())


_load_dotenv()

ENDPOINT_URL = os.environ.get("AWS_ENDPOINT_URL", "http://localhost:4566")
PRESIGN_ENDPOINT_URL = os.environ.get("PRESIGN_ENDPOINT_URL", ENDPOINT_URL)
REGION = os.environ.get("AWS_DEFAULT_REGION", "us-east-1")
BUCKET_NAME = os.environ.get("BUCKET_NAME", "uploads-bucket")
TABLE_NAME = os.environ.get("TABLE_NAME", "processed_files")
PRESIGN_TTL_SECONDS = 300

STATIC_DIR = Path(__file__).parent / "static"

_session = boto3.session.Session(
    aws_access_key_id=os.environ.get("AWS_ACCESS_KEY_ID", "test"),
    aws_secret_access_key=os.environ.get("AWS_SECRET_ACCESS_KEY", "test"),
    region_name=REGION,
)
_s3_config = Config(signature_version="s3v4", s3={"addressing_style": "path"})
_s3 = _session.client("s3", endpoint_url=ENDPOINT_URL, config=_s3_config)

_s3_presign = (
    _s3
    if PRESIGN_ENDPOINT_URL == ENDPOINT_URL
    else _session.client("s3", endpoint_url=PRESIGN_ENDPOINT_URL, config=_s3_config)
)

_table = _session.resource("dynamodb", endpoint_url=ENDPOINT_URL).Table(TABLE_NAME)

app = FastAPI(title="Floci Demo — S3 -> SQS -> Lambda -> DynamoDB")
app.mount("/static", StaticFiles(directory=STATIC_DIR), name="static")

_UNSAFE_KEY_CHARS = re.compile(r"[^A-Za-z0-9._-]+")


class PresignRequest(BaseModel):
    filename: str
    content_type: str = "application/octet-stream"


def _object_key(filename: str) -> str:
    """Build a collision-resistant, slash-free S3 key from a filename."""
    safe = _UNSAFE_KEY_CHARS.sub("_", filename).strip("_") or "file"
    return f"{uuid4().hex[:8]}-{safe}"


def _json_safe(value):
    if isinstance(value, list):
        return [_json_safe(v) for v in value]
    if isinstance(value, dict):
        return {k: _json_safe(v) for k, v in value.items()}
    if isinstance(value, Decimal):
        return int(value) if value % 1 == 0 else float(value)
    return value


@app.get("/")
def index() -> FileResponse:
    return FileResponse(STATIC_DIR / "index.html")


@app.post("/presign")
def presign(req: PresignRequest) -> dict:
    if not req.filename.strip():
        raise HTTPException(status_code=400, detail="filename is required")

    key = _object_key(req.filename)
    try:
        url = _s3_presign.generate_presigned_url(
            "put_object",
            Params={
                "Bucket": BUCKET_NAME,
                "Key": key,
                "ContentType": req.content_type,
            },
            ExpiresIn=PRESIGN_TTL_SECONDS,
        )
    except (BotoCoreError, ClientError) as exc:
        raise HTTPException(status_code=502, detail=f"S3 error: {exc}") from exc

    return {"url": url, "key": key}


@app.get("/status/{key:path}")
def status(key: str) -> JSONResponse:
    try:
        result = _table.get_item(Key={"key": key})
    except (BotoCoreError, ClientError) as exc:
        raise HTTPException(status_code=502, detail=f"DynamoDB error: {exc}") from exc

    item = result.get("Item")
    if not item:
        return JSONResponse({"key": key, "status": "PENDING"})
    return JSONResponse(_json_safe(item))


@app.get("/uploads")
def uploads(limit: int = 50) -> JSONResponse:
    try:
        result = _table.scan(Limit=200)
    except (BotoCoreError, ClientError) as exc:
        raise HTTPException(status_code=502, detail=f"DynamoDB error: {exc}") from exc

    items = result.get("Items", [])
    items.sort(key=lambda it: it.get("processed_at", ""), reverse=True)
    safe_items = _json_safe(items[:limit])

    for item in safe_items:
        try:
            item["url"] = _s3_presign.generate_presigned_url(
                "get_object",
                Params={"Bucket": item["bucket"], "Key": item["key"]},
                ExpiresIn=600,
            )
        except (BotoCoreError, ClientError):
            item["url"] = None

    return JSONResponse({"items": safe_items})
