import uuid
from datetime import datetime, timezone
from decimal import Decimal
import boto3
import os
import json


AWS_REGION = os.getenv("AWS_REGION", "eu-central-1")
ORDERS_TABLE = os.getenv("ORDERS_TABLE", "Orders")
AUDIT_BUCKET = os.getenv("AUDIT_BUCKET", "order-audit-receipts-eu")
ORDER_QUEUE_NAME = os.getenv("ORDER_QUEUE_NAME", "order-events-queue")


def validate_order(order_data: dict) -> None:
    customer_id = order_data.get("customer_id")
    if not isinstance(customer_id, str) or not customer_id.strip():
        raise ValueError("customer_id must be a non-empty string")

    amount = order_data.get("amount")
    if isinstance(amount, bool) or not isinstance(amount, (int, float)) or amount <= 0:
        raise ValueError("amount must be greater than 0")

    currency = order_data.get("currency")
    if currency not in {"EUR", "USD"}:
        raise ValueError("currency must be EUR or USD")


def create_order(order_data: dict) -> dict:
    validate_order(order_data)

    order_id = str(uuid.uuid4())
    created_at = datetime.now(timezone.utc).isoformat()

    order_record = {
        "order_id": order_id,
        "customer_id": order_data["customer_id"].strip(),
        "amount": Decimal(str(order_data["amount"])),
        "currency": order_data["currency"],
        "status": "PENDING",
        "created_at": created_at,
    }

    dynamodb = boto3.resource("dynamodb", region_name=AWS_REGION)
    table = dynamodb.Table(ORDERS_TABLE)
    table.put_item(Item=order_record)

    

    # Write immutable JSON audit receipt to S3
    receipt_key = f"receipts/{order_id}.json"
    s3 = boto3.client("s3", region_name=AWS_REGION)
    s3.put_object(
        Bucket=AUDIT_BUCKET,
        Key=receipt_key,
        Body=json.dumps(order_record, default=str),
        ContentType="application/json",
    )

    # Push ORDER_CREATED event to SQS
    sqs = boto3.client("sqs", region_name=AWS_REGION)
    queue_url = sqs.get_queue_url(QueueName=ORDER_QUEUE_NAME)["QueueUrl"]
    sqs.send_message(
        QueueUrl=queue_url,
        MessageBody=json.dumps(
            {
                "event_type": "ORDER_CREATED",
                "order_id": order_id,
                "customer_id": order_record["customer_id"],
                "amount": str(order_record["amount"]),
                "currency": order_record["currency"],
            }
        ),
    )
    return order_record