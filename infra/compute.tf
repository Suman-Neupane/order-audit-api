# 1. IAM Role for Lambda Execution
resource "aws_iam_role" "lambda_exec" {
  name = "${var.project_name}-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

# 2. Least-Privilege Inline Policy (Scoped to Exact Resource ARNs)
resource "aws_iam_role_policy" "lambda_least_privilege" {
  name = "${var.project_name}-least-privilege"
  role = aws_iam_role.lambda_exec.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "arn:aws:logs:${var.aws_region}:*:*"
      },
      {
        Effect   = "Allow"
        Action   = ["dynamodb:PutItem", "dynamodb:GetItem", "dynamodb:UpdateItem"]
        Resource = aws_dynamodb_table.orders.arn
      },
      {
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = "${aws_s3_bucket.audit_receipts.arn}/receipts/*"
      },
      {
        Effect = "Allow"
        Action = [
          "sqs:SendMessage",
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueUrl",
          "sqs:GetQueueAttributes"
        ]
        Resource = aws_sqs_queue.order_events.arn
      }
    ]
  })
}

# 3. Order API Lambda (ARM64 Graviton2 for FinOps)
resource "aws_lambda_function" "order_api" {
  function_name = "${var.project_name}-api"
  role          = aws_iam_role.lambda_exec.arn
  runtime       = "python3.12"
  architectures = ["arm64"]
  handler       = "src.order_service.lambda_handler"
  filename      = "${path.module}/lambda_package.zip"
  timeout       = 10

  environment {
    variables = {
      ORDERS_TABLE     = aws_dynamodb_table.orders.name
      AUDIT_BUCKET     = aws_s3_bucket.audit_receipts.bucket
      ORDER_QUEUE_NAME = aws_sqs_queue.order_events.name
    }
  }
}

# 4. SQS Worker Lambda + Event Source Mapping
resource "aws_lambda_function" "order_worker" {
  function_name = "${var.project_name}-worker"
  role          = aws_iam_role.lambda_exec.arn
  runtime       = "python3.12"
  architectures = ["arm64"]
  handler       = "src.worker.lambda_handler"
  filename      = "${path.module}/lambda_package.zip"
  timeout       = 25

  environment {
    variables = {
      ORDERS_TABLE     = aws_dynamodb_table.orders.name
      ORDER_QUEUE_NAME = aws_sqs_queue.order_events.name
    }
  }
}

resource "aws_lambda_event_source_mapping" "sqs_trigger" {
  event_source_arn = aws_sqs_queue.order_events.arn
  function_name    = aws_lambda_function.order_worker.arn
  batch_size       = 1
}

# 5. HTTP API Gateway v2 (POST /orders)
resource "aws_apigatewayv2_api" "orders_api" {
  name          = "${var.project_name}-http-api"
  protocol_type = "HTTP"
}

resource "aws_apigatewayv2_integration" "order_lambda" {
  api_id                 = aws_apigatewayv2_api.orders_api.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.order_api.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "post_orders" {
  api_id    = aws_apigatewayv2_api.orders_api.id
  route_key = "POST /orders"
  target    = "integrations/${aws_apigatewayv2_integration.order_lambda.id}"
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.orders_api.id
  name        = "$default"
  auto_deploy = true
}

resource "aws_lambda_permission" "apigw_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.order_api.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.orders_api.execution_arn}/*/*"
}

output "api_endpoint" {
  description = "HTTP API Gateway endpoint URL"
  value       = aws_apigatewayv2_api.orders_api.api_endpoint
}