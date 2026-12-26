"""Returns the active announcement for the Connect announcement module."""
import logging
import os
import time

import boto3

logger = logging.getLogger()
logger.setLevel(logging.INFO)

TABLE = boto3.resource("dynamodb").Table(os.environ["TABLE_NAME"])


def lambda_handler(event, context):
    now = int(time.time())
    items = TABLE.scan().get("Items", [])
    active = [
        i for i in items
        if i.get("Active") is True
        and int(i.get("StartsAt", 0)) <= now
        and (not i.get("EndsAt") or int(i["EndsAt"]) > now)
    ]
    if not active:
        return {"hasAnnouncement": "false", "text": ""}
    active.sort(key=lambda i: int(i.get("StartsAt", 0)), reverse=True)
    # Connect prompts are limited in length, so only the newest announcement is played.
    return {"hasAnnouncement": "true", "text": str(active[0]["Text"])[:500]}
