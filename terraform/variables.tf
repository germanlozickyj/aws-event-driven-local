variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "floci_endpoint" {
  type        = string
  description = "Floci AWS endpoint from Terraform's perspective. Terraform runs inside a container on floci-net, so it uses the internal hostname."
  default     = "http://floci:4566"
}

variable "lambda_endpoint" {
  type        = string
  description = "Endpoint the Lambda container uses to reach Floci. Always the internal hostname."
  default     = "http://floci:4566"
}

variable "bucket_name" {
  type    = string
  default = "uploads-bucket"
}

variable "queue_name" {
  type    = string
  default = "uploads-queue"
}

variable "table_name" {
  type    = string
  default = "processed_files"
}

variable "function_name" {
  type    = string
  default = "processor"
}
