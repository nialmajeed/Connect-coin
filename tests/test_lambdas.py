"""Offline tests for the Lambda handlers using an in-memory fake DynamoDB table.

Run: python3 -m unittest discover -s tests -v
"""
import base64
import importlib
import json
import os
import pathlib
import sys
import types
import unittest
from unittest import mock

ROOT = pathlib.Path(__file__).resolve().parent.parent / "modules"


class FakeConditionalError(Exception):
    pass


class FakeTable:
    def __init__(self):
        self.items = {}
        self.meta = types.SimpleNamespace(client=types.SimpleNamespace(
            exceptions=types.SimpleNamespace(ConditionalCheckFailedException=FakeConditionalError)))

    def get_item(self, Key, **_):
        item = self.items.get(Key[next(iter(Key))])
        return {"Item": dict(item)} if item else {}

    def put_item(self, Item):
        self.items[Item.get("PhoneNumber") or Item["AnnouncementId"]] = dict(Item)

    def update_item(self, Key, UpdateExpression, ExpressionAttributeValues, **_):
        item = self.items.setdefault(Key["PhoneNumber"], {})
        if UpdateExpression.startswith("ADD NumberOfCalls"):
            item["NumberOfCalls"] = item.get("NumberOfCalls", 0) + 1
            item["ExpiresAt"] = ExpressionAttributeValues[":e"]
            return {"Attributes": {"NumberOfCalls": item["NumberOfCalls"]}}
        item["BlockedUntil"] = ExpressionAttributeValues[":b"]
        item["ExpiresAt"] = ExpressionAttributeValues[":e"]
        return {}

    def scan(self):
        return {"Items": list(self.items.values())}


def load(module_path, name, table):
    fake_boto = types.SimpleNamespace(resource=lambda *_: types.SimpleNamespace(Table=lambda _n: table),
                                      client=lambda *_: None)
    sys.modules.pop(name, None)
    sys.path.insert(0, str(module_path))
    try:
        with mock.patch.dict(sys.modules, {"boto3": fake_boto,
                                           "botocore": types.ModuleType("botocore"),
                                           "botocore.exceptions": types.SimpleNamespace(ClientError=FakeConditionalError)}):
            return importlib.import_module(name)
    finally:
        sys.path.pop(0)


def event(phone):
    return {"Details": {"Parameters": {"phone": phone}}}


class RepeatCallerTests(unittest.TestCase):
    def setUp(self):
        env = {"TABLE_NAME": "t", "WINDOW_SECONDS": "3600", "MAX_CALLS": "10", "BLOCK_SECONDS": "3600"}
        self.env = mock.patch.dict(os.environ, env)
        self.env.start()
        self.table = FakeTable()
        self.mod = load(ROOT / "repeat_caller" / "src", "handler", self.table)
        self.now = 1_000_000
        self.clock = mock.patch.object(self.mod.time, "time", side_effect=lambda: self.now)
        self.clock.start()

    def tearDown(self):
        self.clock.stop()
        self.env.stop()

    def test_first_nine_calls_allowed_tenth_blocked(self):
        results = [self.mod.lambda_handler(event("+447700900001"), None)["blocked"] for _ in range(10)]
        self.assertEqual(results, ["false"] * 9 + ["true"])

    def test_blocked_number_stays_blocked_then_recovers(self):
        for _ in range(10):
            self.mod.lambda_handler(event("+447700900001"), None)
        self.now += 1800
        self.assertEqual(self.mod.lambda_handler(event("+447700900001"), None)["blocked"], "true")
        self.now += 1801
        out = self.mod.lambda_handler(event("+447700900001"), None)
        self.assertEqual((out["blocked"], out["numberOfCalls"]), ("false", "1"))

    def test_window_expiry_resets_count(self):
        for _ in range(9):
            self.mod.lambda_handler(event("+447700900002"), None)
        self.now += 3600
        out = self.mod.lambda_handler(event("+447700900002"), None)
        self.assertEqual((out["blocked"], out["numberOfCalls"]), ("false", "1"))

    def test_numbers_are_counted_separately(self):
        for _ in range(9):
            self.mod.lambda_handler(event("+447700900003"), None)
        self.assertEqual(self.mod.lambda_handler(event("+447700900004"), None)["blocked"], "false")

    def test_missing_number_is_allowed(self):
        self.assertEqual(self.mod.lambda_handler({"Details": {"Parameters": {}}}, None)["blocked"], "false")


class AnnouncementTests(unittest.TestCase):
    def setUp(self):
        self.env = mock.patch.dict(os.environ, {"TABLE_NAME": "t"})
        self.env.start()
        self.table = FakeTable()
        src = ROOT / "announcements" / "src"
        self.reader = load(src, "reader", self.table)
        self.admin = load(src, "admin", self.table)

    def tearDown(self):
        self.env.stop()

    def call(self, method, body=None, ann_id=None):
        ev = {"httpMethod": method, "body": json.dumps(body) if body is not None else None,
              "pathParameters": {"id": ann_id} if ann_id else None}
        return self.admin.lambda_handler(ev, None)

    def test_no_announcement(self):
        self.assertEqual(self.reader.lambda_handler({}, None)["hasAnnouncement"], "false")

    def test_create_then_read(self):
        resp = self.call("POST", {"text": "Summer sale on silver coins"})
        self.assertEqual(resp["statusCode"], 201)
        out = self.reader.lambda_handler({}, None)
        self.assertEqual((out["hasAnnouncement"], out["text"]), ("true", "Summer sale on silver coins"))

    def test_inactive_and_expired_are_ignored(self):
        self.call("POST", {"text": "off", "active": False})
        self.call("POST", {"text": "old", "startsAt": 1, "endsAt": 2})
        self.assertEqual(self.reader.lambda_handler({}, None)["hasAnnouncement"], "false")

    def test_validation(self):
        self.assertEqual(self.call("POST", {"text": ""})["statusCode"], 400)
        self.assertEqual(self.call("POST", {"text": "x" * 501})["statusCode"], 400)
        self.assertEqual(self.call("POST", {"text": "ok", "active": "yes"})["statusCode"], 400)
        self.assertEqual(self.call("PATCH", {})["statusCode"], 405)


class TransformTests(unittest.TestCase):
    def test_phone_numbers_are_hashed(self):
        with mock.patch.dict(os.environ, {"SALT_SECRET_ARN": "arn"}):
            mod = load(ROOT / "data_lake" / "src", "transform", FakeTable())
        mod._salt = b"salt"
        ctr = {"ContactId": "1", "CustomerEndpoint": {"Address": "+447700900001", "Type": "TELEPHONE_NUMBER"}}
        ddb = {"dynamodb": {"Keys": {"PhoneNumber": {"S": "+447700900001"}}}}
        recs = [{"recordId": str(i), "data": base64.b64encode(json.dumps(d).encode()).decode()}
                for i, d in enumerate((ctr, ddb))]
        out = mod.lambda_handler({"records": recs}, None)["records"]
        decoded = [base64.b64decode(o["data"]).decode() for o in out]
        self.assertTrue(all(o["result"] == "Ok" and d.endswith("\n") for o, d in zip(out, decoded)))
        self.assertNotIn("+4477", "".join(decoded))
        self.assertEqual(json.loads(decoded[0])["CustomerEndpoint"]["Address"],
                         json.loads(decoded[1])["dynamodb"]["Keys"]["PhoneNumber"]["S"])


if __name__ == "__main__":
    unittest.main()
