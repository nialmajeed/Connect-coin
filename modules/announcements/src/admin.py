"""CRUD for announcements, behind API Gateway (API key).

GET    /announcements
POST   /announcements        {"text": "...", "active": true, "startsAt": epoch, "endsAt": epoch}
PUT    /announcements/{id}   any of the fields above
DELETE /announcements/{id}
"""
import json
import logging
import os
import time
import uuid

import boto3

logger = logging.getLogger()
logger.setLevel(logging.INFO)

TABLE = boto3.resource("dynamodb").Table(os.environ["TABLE_NAME"])
MAX_TEXT = 500


def _resp(status, body):
    return {"statusCode": status, "headers": {"Content-Type": "application/json"},
            "body": json.dumps(body, default=int)}


def _validate(body, partial):
    out = {}
    if "text" in body or not partial:
        text = body.get("text")
        if not isinstance(text, str) or not text.strip() or len(text) > MAX_TEXT:
            raise ValueError(f"text must be a non-empty string up to {MAX_TEXT} characters")
        out["Text"] = text.strip()
    if "active" in body:
        if not isinstance(body["active"], bool):
            raise ValueError("active must be true or false")
        out["Active"] = body["active"]
    for api_name, attr in (("startsAt", "StartsAt"), ("endsAt", "EndsAt")):
        if api_name in body and body[api_name] is not None:
            if not isinstance(body[api_name], int) or body[api_name] < 0:
                raise ValueError(f"{api_name} must be epoch seconds")
            out[attr] = body[api_name]
    return out


def lambda_handler(event, context):
    method = event.get("httpMethod")
    ann_id = (event.get("pathParameters") or {}).get("id")
    try:
        body = json.loads(event.get("body") or "{}")
        if not isinstance(body, dict):
            raise ValueError("body must be a JSON object")

        if method == "GET":
            return _resp(200, {"announcements": TABLE.scan().get("Items", [])})

        if method == "POST":
            item = _validate(body, partial=False)
            item.setdefault("Active", True)
            item.setdefault("StartsAt", int(time.time()))
            item["AnnouncementId"] = str(uuid.uuid4())
            TABLE.put_item(Item=item)
            return _resp(201, item)

        if method == "PUT" and ann_id:
            changes = _validate(body, partial=True)
            if not changes:
                raise ValueError("no valid fields to update")
            names = {f"#{k}": k for k in changes}
            values = {f":{k}": v for k, v in changes.items()}
            expr = "SET " + ", ".join(f"#{k} = :{k}" for k in changes)
            resp = TABLE.update_item(
                Key={"AnnouncementId": ann_id}, UpdateExpression=expr,
                ConditionExpression="attribute_exists(AnnouncementId)",
                ExpressionAttributeNames=names, ExpressionAttributeValues=values,
                ReturnValues="ALL_NEW")
            return _resp(200, resp["Attributes"])

        if method == "DELETE" and ann_id:
            TABLE.delete_item(Key={"AnnouncementId": ann_id},
                              ConditionExpression="attribute_exists(AnnouncementId)")
            return _resp(204, {})

        return _resp(405, {"message": "method not allowed"})
    except ValueError as err:
        return _resp(400, {"message": str(err)})
    except json.JSONDecodeError:
        return _resp(400, {"message": "body must be valid JSON"})
    except TABLE.meta.client.exceptions.ConditionalCheckFailedException:
        return _resp(404, {"message": "announcement not found"})
    except Exception:  # noqa: BLE001
        logger.exception("Unhandled error")
        return _resp(500, {"message": "internal error"})
