import json

import boto3
import pytest

from src.order_service import AUDIT_BUCKET, AWS_REGION, ORDERS_TABLE, create_order
from src.worker import process_next_order


def test_invalid_order_rejected():
    with pytest.raises(ValueError):
        create_order({"customer_id": "", "amount": -10, "currency": "EUR"})

    with pytest.raises(ValueError):
        create_order({"customer_id": "cust-1", "amount": 25.0, "currency": "GBP"})


def test_full_order_and_worker_flow():
    # 1. Create an order
    order = create_order(
        {"customer_id": "cust-pytest-01", "amount": 75.25, "currency": "EUR"}
    )
    order_id = order["order_id"]
    assert order["status"] == "PENDING"

    # 2. Verify JSON audit receipt exists in S3
    s3 = boto3.client("s3", region_name=AWS_REGION)
    obj = s3.get_object(Bucket=AUDIT_BUCKET, Key=f"receipts/{order_id}.json")
    receipt = json.loads(obj["Body"].read().decode("utf-8"))
    # TODO 1: assert receipt["customer_id"] == "cust-pytest-01"
    # TODO 2: assert receipt["amount"] == "75.25"

    # 3. Run the SQS worker and verify it processed our order_id
    processed_id = process_next_order()
    assert processed_id == order_id

    # 4. Verify DynamoDB now shows PROCESSED and has processed_at
    dynamodb = boto3.resource("dynamodb", region_name=AWS_REGION)
    table = dynamodb.Table(ORDERS_TABLE)
    item = table.get_item(Key={"order_id": order_id})["Item"]
    # TODO 3: assert item["status"] == "PROCESSED"
    assert "processed_at" in item

    # 5. Verify queue is now empty
    assert process_next_order() is None