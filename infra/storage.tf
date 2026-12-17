# 1. S3 Audit Bucket (Private, Encrypted, Versioned)
resource "aws_s3_bucket" "audit_receipts" {
  bucket_prefix = "${var.project_name}-receipts-"
}

resource "aws_s3_bucket_public_access_block" "audit_receipts" {
  bucket                  = aws_s3_bucket.audit_receipts.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "audit_receipts" {
  bucket = aws_s3_bucket.audit_receipts.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "audit_receipts" {
  bucket = aws_s3_bucket.audit_receipts.id

  versioning_configuration {
    status = "Enabled"
  }
}

# 2. DynamoDB Orders Table (On-Demand + Encrypted + PITR)
resource "aws_dynamodb_table" "orders" {
  name         = "${var.project_name}-orders"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "order_id"

  attribute {
    name = "order_id"
    type = "S"
  }

  server_side_encryption {
    enabled = true
  }

  point_in_time_recovery {
    enabled = true
  }
}

# 3. SQS Dead-Letter Queue & Main Order Queue
resource "aws_sqs_queue" "order_events_dlq" {
  name                    = "${var.project_name}-events-dlq"
  sqs_managed_sse_enabled = true
}

resource "aws_sqs_queue" "order_events" {
  name                       = "${var.project_name}-events"
  visibility_timeout_seconds = 30
  sqs_managed_sse_enabled    = true

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.order_events_dlq.arn
    maxReceiveCount     = 3
  })
}