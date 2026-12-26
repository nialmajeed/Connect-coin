"""Repeat caller check, called from the Connect repeat-caller module.

Counts calls per phone number inside a rolling window. When the count reaches
the maximum, the number is blocked for a fixed period.

Table item: PhoneNumber (key), NumberOfCalls, WindowStart, BlockedUntil, ExpiresAt (TTL).
"""
import logging
import os
import time

import boto3
from botocore.exceptions import ClientError

logger = logging.getLogger()
logger.setLevel(logging.INFO)

TABLE = boto3.resource("dynamodb").Table(os.environ["TABLE_NAME"])
WINDOW = int(os.environ["WINDOW_SECONDS"])
MAX_CALLS = int(os.environ["MAX_CALLS"])
BLOCK = int(os.environ["BLOCK_SECONDS"])
TTL_BUFFER = 3600


def _mask(number):
    return number[:3] + "****" + number[-4:] if len(number) > 7 else "****"


def _result(blocked, calls, blocked_until=0):
    return {"blocked": "true" if blocked else "false",
            "numberOfCalls": str(calls),
            "blockedUntil": str(blocked_until)}


def _block(phone, now, calls):
    until = now + BLOCK
    TABLE.update_item(
        Key={"PhoneNumber": phone},
        UpdateExpression="SET BlockedUntil = :b, ExpiresAt = :e",
        ExpressionAttributeValues={":b": until, ":e": until + TTL_BUFFER},
    )
    return _result(True, calls, until)


def lambda_handler(event, context):
    phone = (event.get("Details", {}).get("Parameters", {}) or {}).get("phone", "").strip()
    if not phone:
        logger.warning("No phone number supplied, allowing call")
        return _result(False, 0)

    now = int(time.time())
    item = TABLE.get_item(Key={"PhoneNumber": phone}, ConsistentRead=True).get("Item")

    if item and int(item.get("BlockedUntil", 0)) > now:
        logger.info("Blocked caller %s", _mask(phone))
        return _result(True, int(item.get("NumberOfCalls", 0)), int(item["BlockedUntil"]))

    in_window = item and now - int(item.get("WindowStart", 0)) < WINDOW and not item.get("BlockedUntil")
    if in_window:
        try:
            resp = TABLE.update_item(
                Key={"PhoneNumber": phone},
                UpdateExpression="ADD NumberOfCalls :one SET ExpiresAt = :e",
                ConditionExpression="WindowStart = :ws",
                ExpressionAttributeValues={":one": 1, ":ws": item["WindowStart"],
                                           ":e": int(item["WindowStart"]) + WINDOW + TTL_BUFFER},
                ReturnValues="UPDATED_NEW",
            )
            calls = int(resp["Attributes"]["NumberOfCalls"])
        except ClientError as err:
            if err.response["Error"]["Code"] != "ConditionalCheckFailedException":
                raise
            calls = int(item.get("NumberOfCalls", 0)) + 1
    else:
        # New window (first call, window expired, or previous block ended).
        calls = 1
        TABLE.put_item(Item={"PhoneNumber": phone, "NumberOfCalls": 1, "WindowStart": now,
                             "ExpiresAt": now + WINDOW + TTL_BUFFER})

    if calls >= MAX_CALLS:
        logger.info("Blocking caller %s after %s calls", _mask(phone), calls)
        return _block(phone, now, calls)
    return _result(False, calls)
