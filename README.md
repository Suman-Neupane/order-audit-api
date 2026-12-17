# Serverless Event-Driven Order & Audit API (AWS / Terraform)

A production-patterned, serverless event-driven order processing pipeline built with **Python (`boto3`)**, **Amazon S3**, **DynamoDB**, **SQS (+ DLQ)**, **AWS Lambda**, **HTTP API Gateway**, and **Terraform**, designed with **EU data residency (`eu-central-1`)**, **least-privilege security**, and **FinOps** best practices.

Developed and integration-tested locally at **$0 cloud cost** using the official **AWS Emulator**.

---

## Architecture

```mermaid
flowchart LR
    Client["Client (POST /orders)"] --> APIGW["HTTP API Gateway v2"]
    APIGW --> OrderLambda["Order API Lambda (Python 3.12 / ARM64)"]
    OrderLambda --> DDB["DynamoDB: Orders (PENDING)"]
    OrderLambda --> S3["S3: Audit Receipts (AES256, Private)"]
    OrderLambda --> SQS["SQS: order-events"]
    SQS -->|"Event Source Mapping"| WorkerLambda["Worker Lambda (Python 3.12 / ARM64)"]
    SQS -->|"After 3 failures"| DLQ["SQS Dead-Letter Queue"]
    WorkerLambda -->|"Update status -> PROCESSED"| DDB
```

---

## Security, GDPR & EU Data Residency (`eu-central-1`)
- **EU Region Pinning:** All resources default to Frankfurt (`eu-central-1`).
- **Least-Privilege IAM:** Lambda execution policies grant only exact required actions (`PutItem`, `GetItem`, `UpdateItem`, `PutObject`, `SendMessage`, `ReceiveMessage`, `DeleteMessage`) scoped strictly to specific resource ARNs—zero wildcard (`*`) data access.
- **Encryption & Immutability:** S3 audit receipts enforce AES256 encryption at rest, Block Public Access, and Versioning. DynamoDB enables encryption at rest and Point-in-Time Recovery (PITR). SQS enables server-side encryption.
- **Resilience:** SQS Visibility Timeout (30s) + Dead-Letter Queue (`maxReceiveCount = 3`) prevent message loss and infinite retry loops.

---

## FinOps Design Choices
- **DynamoDB On-Demand (`PAY_PER_REQUEST`):** $0 idle cost for variable workloads.
- **AWS Lambda on `arm64` (Graviton2):** ~20% better price-performance vs. x86_64.
- **HTTP API Gateway v2:** ~70% cheaper than legacy REST API v1.
- **Automated Cost Tagging:** Terraform `default_tags` (`Project`, `ManagedBy`, `Compliance`) enable AWS Cost Explorer tracking.
- **$0 Local Dev & CI Testing:** Full S3 + DynamoDB + SQS integration tests run in ~1.5s against AWS Emulator.

---

## Local Emulator vs. Production AWS

| Aspect | Local (AWS Emulator) | Production (AWS `eu-central-1`) |
| :--- | :--- | :--- |
| **Endpoint & TLS** | `https://127.0.0.1:9297` + local `ca.pem` | Public AWS endpoints (TLS) |
| **State Persistence** | In-memory (resets on container restart) | Persistent, encrypted, PITR & S3 versioning |
| **Worker Trigger** | Direct `process_next_order()` call / `pytest` | Managed SQS Event Source Mapping -> Lambda |
| **Provisioning** | AWS CLI against local emulator | Terraform (`infra/`) |

---

## Quickstart (Local Testing with AWS Emulator)

```bash
# 1. Create & activate virtual environment
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt

# 2. Point AWS CLI & boto3 to running AWS Emulator (port 9297, eu-central-1)
export AWS_ENDPOINT_URL="https://127.0.0.1:9297"
export AWS_SHARED_CREDENTIALS_FILE="$HOME/.aws/emulator/9297/emulator_credentials"
export AWS_CONFIG_FILE="$HOME/.aws/emulator/9297/config"
export AWS_CA_BUNDLE="$HOME/.aws/emulator/9297/ca.pem"
export AWS_EC2_METADATA_DISABLED=true
export AWS_DISABLE_HOST_PREFIX_INJECTION=true
export AWS_REGION="eu-central-1"
export AWS_DEFAULT_REGION="eu-central-1"

# 3. Run automated integration tests
python -m pytest -v

# 4. Validate Terraform infrastructure
cd infra && terraform init && terraform validate
```