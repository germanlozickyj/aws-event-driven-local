# Floci demo — full S3 -> SQS -> Lambda -> DynamoDB pipeline as Terraform.

terraform {
  required_version = ">= 1.5"
  required_providers {
    aws     = { source = "hashicorp/aws", version = "~> 5.0" }
    archive = { source = "hashicorp/archive", version = "~> 2.0" }
  }
}

provider "aws" {
  region     = var.aws_region
  access_key = "test"
  secret_key = "test"

  # Floci accepts any creds and does not run a metadata service.
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true

  # Required: virtual-host-style S3 URLs would resolve to bucket.floci, which
  # does not exist on the Docker network.
  s3_use_path_style = true

  endpoints {
    s3       = var.floci_endpoint
    sqs      = var.floci_endpoint
    lambda   = var.floci_endpoint
    dynamodb = var.floci_endpoint
    iam      = var.floci_endpoint
  }
}

# ── S3 bucket + CORS for direct browser PUT ───────────────────────────────
resource "aws_s3_bucket" "uploads" {
  bucket        = var.bucket_name
  force_destroy = true # so `terraform destroy` can clear non-empty buckets
}

resource "aws_s3_bucket_cors_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  cors_rule {
    allowed_methods = ["PUT", "GET"]
    allowed_origins = ["*"]
    allowed_headers = ["*"]
    expose_headers  = ["ETag"]
    max_age_seconds = 3000
  }
}

# ── SQS queue + resource policy ───────────────────────────────────────────
resource "aws_sqs_queue" "uploads" {
  name = var.queue_name
}

# S3 refuses to wire up a bucket notification unless the target queue's
# policy already allows it. This MUST exist before aws_s3_bucket_notification.
resource "aws_sqs_queue_policy" "uploads" {
  queue_url = aws_sqs_queue.uploads.url

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowS3SendMessage"
      Effect    = "Allow"
      Principal = { Service = "s3.amazonaws.com" }
      Action    = "sqs:SendMessage"
      Resource  = aws_sqs_queue.uploads.arn
      Condition = {
        ArnLike = { "aws:SourceArn" = aws_s3_bucket.uploads.arn }
      }
    }]
  })
}

# ── S3 -> SQS notification (s3:ObjectCreated:*) ──────────────────────────
resource "aws_s3_bucket_notification" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  queue {
    id        = "uploads-to-sqs"
    queue_arn = aws_sqs_queue.uploads.arn
    events    = ["s3:ObjectCreated:*"]
  }

  depends_on = [aws_sqs_queue_policy.uploads]
}

# ── DynamoDB table ────────────────────────────────────────────────────────
resource "aws_dynamodb_table" "processed_files" {
  name         = var.table_name
  hash_key     = "key"
  billing_mode = "PAY_PER_REQUEST"

  attribute {
    name = "key"
    type = "S"
  }
}

# ── IAM execution role for the Lambda ────────────────────────────────────
resource "aws_iam_role" "lambda_exec" {
  name = "lambda-exec"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# ── Lambda function ──────────────────────────────────────────────────────
# archive_file builds function.zip on the fly — no separate packaging script.
data "archive_file" "handler" {
  type        = "zip"
  source_file = "${path.module}/../lambda/handler.py"
  output_path = "${path.module}/function.zip"
}

resource "aws_lambda_function" "processor" {
  function_name = var.function_name
  runtime       = "python3.12"
  handler       = "handler.handler"
  role          = aws_iam_role.lambda_exec.arn
  timeout       = 30

  filename         = data.archive_file.handler.output_path
  source_code_hash = data.archive_file.handler.output_base64sha256

  environment {
    variables = {
      # Inside Docker the emulator is reachable as `floci`, never localhost.
      AWS_ENDPOINT_URL = var.lambda_endpoint
      TABLE_NAME       = var.table_name
    }
  }
}

# ── Event source mapping: SQS -> Lambda ─────────────────────────────────
resource "aws_lambda_event_source_mapping" "sqs_to_lambda" {
  event_source_arn = aws_sqs_queue.uploads.arn
  function_name    = aws_lambda_function.processor.arn
  batch_size       = 5
}
