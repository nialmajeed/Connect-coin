"""Firehose transform: hashes phone numbers before records reach the data lake.

Hashes with HMAC-SHA256 and a salt from Secrets Manager, so the same number maps
to the same value (repeat caller analysis still works) but the number is not stored.
Also appends a newline so each record is one JSON line for Athena.
"""
import base64
import hashlib
import hmac
import json
import os

import boto3

_salt = None

PHONE_PATHS = (
    ("CustomerEndpoint", "Address"),
    ("TransferredToEndpoint", "Address"),
)


def _get_salt():
    global _salt
    if _salt is None:
        resp = boto3.client("secretsmanager").get_secret_value(SecretId=os.environ["SALT_SECRET_ARN"])
        _salt = resp["SecretString"].encode()
    return _salt


def _hash(value):
    return hmac.new(_get_salt(), str(value).encode(), hashlib.sha256).hexdigest()


def _scrub(doc):
    # Contact trace records and similar documents.
    for parent, key in PHONE_PATHS:
        node = doc.get(parent)
        if isinstance(node, dict) and node.get(key):
            node[key] = _hash(node[key])
    # DynamoDB stream records: Keys, NewImage, OldImage hold {"PhoneNumber": {"S": "..."}}.
    ddb = doc.get("dynamodb")
    if isinstance(ddb, dict):
        for section in ("Keys", "NewImage", "OldImage"):
            attr = (ddb.get(section) or {}).get("PhoneNumber")
            if isinstance(attr, dict) and attr.get("S"):
                attr["S"] = _hash(attr["S"])
    return doc


def lambda_handler(event, context):
    out = []
    for record in event["records"]:
        try:
            doc = _scrub(json.loads(base64.b64decode(record["data"])))
            payload = base64.b64encode((json.dumps(doc) + "\n").encode()).decode()
            out.append({"recordId": record["recordId"], "result": "Ok", "data": payload})
        except Exception:  # noqa: BLE001 - failed records go to the error prefix, unmodified
            out.append({"recordId": record["recordId"], "result": "ProcessingFailed", "data": record["data"]})
    return {"records": out}
