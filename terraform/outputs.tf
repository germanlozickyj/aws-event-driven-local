output "bucket" {
  value = aws_s3_bucket.uploads.id
}

output "queue_arn" {
  value = aws_sqs_queue.uploads.arn
}

output "table" {
  value = aws_dynamodb_table.processed_files.name
}

output "lambda_arn" {
  value = aws_lambda_function.processor.arn
}

output "esm_uuid" {
  value = aws_lambda_event_source_mapping.sqs_to_lambda.uuid
}

output "summary" {
  value = <<-EOT

    ============================================================
     Floci pipeline ready (provisioned via Terraform)
    ============================================================
     S3 bucket       : s3://${aws_s3_bucket.uploads.id}  (CORS: PUT,GET *)
     SQS queue ARN   : ${aws_sqs_queue.uploads.arn}
     DynamoDB table  : ${aws_dynamodb_table.processed_files.name}  (PK: key)
     Lambda function : ${aws_lambda_function.processor.arn}
     ESM UUID        : ${aws_lambda_event_source_mapping.sqs_to_lambda.uuid}
    ------------------------------------------------------------
     Next:  uvicorn web.server:app --port 8000  ->  http://localhost:8000
     Or validate headless:  ./scripts/test.sh
    ============================================================
  EOT
}
