import json
from datetime import datetime, timezone
from typing import Optional

import boto3

from src.order_service import AWS_REGION, ORDER_QUEUE_NAME, ORDERS_TABLE


def process_next_order() -> Optional[str]:
    sqs = boto3.client("sqs", region_name=AWS_REGION)
    queue_url = sqs.get_queue_url(QueueName=ORDER_QUEUE_NAME)["QueueUrl"]

    response = sqs.receive_message(
        QueueUrl=queue_url,
        MaxNumberOfMessages=1,
        WaitTimeSeconds=1,
    )

    messages = response.get("Messages", [])
    if not messages:
        return None

    message = messages[0]
    body = json.loads(message["Body"])
    order_id = body["order_id"]
    receipt_handle = message["ReceiptHandle"]

    # 1. Update order status to "PROCESSED" in DynamoDB
    dynamodb = boto3.resource("dynamodb", region_name=AWS_REGION)
    table = dynamodb.Table(ORDERS_TABLE)
    processed_at = datetime.now(timezone.utc).isoformat()
    table.update_item(
        Key={"order_id": order_id},  # TODO: pass order_id
        UpdateExpression="SET #st = :new_status, processed_at = :processed_at",
        ExpressionAttributeNames={"#st": "status"},
        ExpressionAttributeValues={
            ":new_status": "PROCESSED",
            ":processed_at": processed_at,
        },
    )

    # 2. Delete the message from SQS ONLY after DynamoDB succeeded
    sqs.delete_message(
        QueueUrl=queue_url,       # TODO: pass queue_url
        ReceiptHandle=receipt_handle,  # TODO: pass receipt_handle
    )

    return order_id