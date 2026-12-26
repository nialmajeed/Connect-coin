# Security and data
- Encrypt S3, DynamoDB, CloudWatch logs and Connect storage with the project KMS key.
- S3: block public access, enforce TLS, versioning on, lifecycle rules on recordings.
- IAM: one role per Lambda, least privilege, scoped to specific table and key ARNs.
- Phone numbers are personal data: do not log them in full. Mask in Lambda logs, for example `+44****1234`.
- DynamoDB: point-in-time recovery on, TTL on expiring data.
- API Gateway: authentication required, throttling, access logs. No unauthenticated admin endpoints.
- Lambda: pin runtime (Python 3.12), set timeouts and reserved concurrency, no secrets in environment variables.
