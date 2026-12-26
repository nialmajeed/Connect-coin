#!/usr/bin/env python3
"""Generates the Amazon Connect flow templates in modules/contact_flows/flows/.

Run:  python3 scripts/build_flows.py
The output (*.json.tftpl) is committed and rendered by Terraform's templatefile().
Placeholders like ${menu_bot_alias_arn} are Terraform template variables.
Also checks that every transition points at an existing action.
"""
import json
import pathlib
import sys

OUT = pathlib.Path(__file__).resolve().parent.parent / "modules" / "contact_flows" / "flows"

NO_MATCH = "NoMatchingError"


class Flow:
    def __init__(self, start, module=False):
        self.start = start
        self.module = module
        self.actions = []

    def add(self, ident, type_, params, next_=None, errors=None, conditions=None):
        t = {}
        if type_ not in ("DisconnectParticipant", "EndFlowModuleExecution"):
            t = {"NextAction": next_,
                 "Errors": [{"NextAction": n, "ErrorType": e} for e, n in (errors or {}).items()],
                 "Conditions": [{"NextAction": n, "Condition": {"Operator": "Equals", "Operands": [v]}}
                                for v, n in (conditions or [])]}
        self.actions.append({"Identifier": ident, "Type": type_, "Parameters": params, "Transitions": t})

    # --- block helpers -------------------------------------------------------
    def attrs(self, ident, values, next_, err):
        self.add(ident, "UpdateContactAttributes", {"Attributes": values, "TargetContact": "Current"},
                 next_, {NO_MATCH: err})

    def say(self, ident, text, next_, err):
        self.add(ident, "MessageParticipant", {"Text": text}, next_, {NO_MATCH: err})

    def disconnect(self, ident):
        self.add(ident, "DisconnectParticipant", {})

    def compare(self, ident, value, equals, yes, no, err=None):
        self.add(ident, "Compare", {"ComparisonValue": value}, no,
                 {"NoMatchingCondition": err or no}, [(equals, yes)])

    def lambda_(self, ident, arn, attributes, next_, err):
        self.add(ident, "InvokeLambdaFunction",
                 {"LambdaFunctionARN": arn, "InvocationTimeLimitSeconds": "5", "InvocationType": "SYNCHRONOUS",
                  "LambdaInvocationAttributes": attributes, "ResponseValidation": {"ResponseType": "STRING_MAP"}},
                 next_, {NO_MATCH: err})

    # --- output --------------------------------------------------------------
    def validate(self, name):
        ids = [a["Identifier"] for a in self.actions]
        assert len(ids) == len(set(ids)), f"{name}: duplicate identifiers"
        assert len(ids) <= 250, f"{name}: too many actions"
        known = set(ids)
        assert self.start in known, f"{name}: bad StartAction"
        for a in self.actions:
            assert len(a["Identifier"]) <= 50 and not any(c in a["Identifier"] for c in "%:(\\/)=$,;[]{}")
            t = a["Transitions"]
            targets = [t.get("NextAction")] if t else []
            targets += [e["NextAction"] for e in t.get("Errors", [])]
            targets += [c["NextAction"] for c in t.get("Conditions", [])]
            for target in [x for x in targets if x is not None]:
                assert target in known, f"{name}: {a['Identifier']} points at missing action {target}"
        reachable, queue = set(), [self.start]
        while queue:
            cur = queue.pop()
            if cur in reachable:
                continue
            reachable.add(cur)
            t = next(a for a in self.actions if a["Identifier"] == cur)["Transitions"]
            queue += [x for x in ([t.get("NextAction")] + [e["NextAction"] for e in t.get("Errors", [])]
                                  + [c["NextAction"] for c in t.get("Conditions", [])]) if x]
        assert reachable == known, f"{name}: unreachable actions {known - reachable}"

    def layout(self):
        """Left-to-right layout by breadth-first depth so the console editor is readable."""
        depth, queue = {self.start: 0}, [self.start]
        by_id = {a["Identifier"]: a for a in self.actions}
        while queue:
            cur = queue.pop(0)
            t = by_id[cur]["Transitions"]
            nxt = [t.get("NextAction")] + [e["NextAction"] for e in t.get("Errors", [])] \
                + [c["NextAction"] for c in t.get("Conditions", [])]
            for n in [x for x in nxt if x]:
                if n not in depth:
                    depth[n] = depth[cur] + 1
                    queue.append(n)
        rows, meta = {}, {}
        for ident in [a["Identifier"] for a in self.actions]:
            d = depth[ident]
            rows[d] = rows.get(d, -1) + 1
            meta[ident] = {"Position": {"x": 180 + d * 300, "y": 40 + rows[d] * 170}}
        return meta

    def render(self, name):
        self.validate(name)
        doc = {"Version": "2019-10-30", "StartAction": self.start,
               "Metadata": {"EntryPointPosition": {"x": 20, "y": 40}, "ActionMetadata": self.layout()},
               "Actions": self.actions}
        if self.module:
            doc["Settings"] = {"InputParameters": [], "OutputParameters": [],
                               "Transitions": [{"DisplayName": "Success", "ReferenceName": "Success", "Description": ""},
                                               {"DisplayName": "Error", "ReferenceName": "Error", "Description": ""}]}
        return json.dumps(doc, indent=2) + "\n"


# ============================================================ announcement module
def announcement_module():
    f = Flow("get-announcement", module=True)
    f.lambda_("get-announcement", "${announcement_reader_arn}", {}, "has-announcement", "end")
    f.compare("has-announcement", "$.External.hasAnnouncement", "true", "play-announcement", "end")
    f.say("play-announcement", "$.External.text", "end", "end")
    f.add("end", "EndFlowModuleExecution", {})
    return f


# ========================================================== repeat caller module
def repeat_caller_module():
    f = Flow("check-caller", module=True)
    # Fail open: if the check errors, the caller continues.
    f.lambda_("check-caller", "${repeat_caller_arn}", {"phone": "$.CustomerEndpoint.Address"},
              "is-blocked", "end")
    f.compare("is-blocked", "$.External.blocked", "true", "mark-blocked", "end")
    f.attrs("mark-blocked", {"Blocked": "true"}, "play-blocked", "play-blocked")
    f.say("play-blocked",
          "We have received a lot of calls from this number. Please call back later. Goodbye.",
          "hang-up", "hang-up")
    f.disconnect("hang-up")
    f.add("end", "EndFlowModuleExecution", {})
    return f


# ================================================================== main flow
def main_flow():
    f = Flow("set-voice")
    f.add("set-voice", "UpdateContactTextToSpeechVoice",
          {"TextToSpeechVoice": "Amy", "TextToSpeechEngine": "Neural", "TextToSpeechStyle": "None"},
          "set-logging", {NO_MATCH: "set-logging"})
    f.add("set-logging", "UpdateFlowLoggingBehavior", {"FlowLoggingBehavior": "Enabled"}, "set-recording")
    f.add("set-recording", "UpdateContactRecordingBehavior",
          {"RecordingBehavior": {"RecordedParticipants": ["Agent", "Customer"]},
           "AnalyticsBehavior": {"Enabled": "True", "AnalyticsLanguage": "en-GB",
                                 "ChannelConfiguration": {"Voice": {"AnalyticsModes": ["PostContact"]}},
                                 "SentimentConfiguration": {"Enabled": "True"}}},
          "set-language")
    f.add("set-language", "UpdateContactData", {"LanguageCode": "en-GB"}, "init-attributes",
          {NO_MATCH: "init-attributes"})
    f.attrs("init-attributes",
            {"Intent": "unknown", "InHours": "false", "Escalated": "false", "AiResolved": "false", "Blocked": "false"},
            "run-announcement", "run-announcement")

    for ident, module_id, nxt in (("run-announcement", "${announcement_module_id}", "run-repeat-caller"),
                                  ("run-repeat-caller", "${repeat_caller_module_id}", "check-hours")):
        f.add(ident, "InvokeFlowModule", {"FlowModuleId": module_id}, nxt, {NO_MATCH: nxt})

    # Hours check: errors are treated as out of hours (no escalation).
    f.add("check-hours", "CheckHoursOfOperation", {"HoursOfOperationId": "${hours_of_operation_id}"},
          "in-hours-false", {"NoMatchingCondition": "in-hours-false"},
          [("True", "in-hours-true"), ("False", "in-hours-false")])
    f.attrs("in-hours-true", {"InHours": "true"}, "menu", "menu")
    f.attrs("in-hours-false", {"InHours": "false"}, "menu", "menu")

    f.add("menu", "ConnectParticipantWithLexBot",
          {"Text": "Welcome to the coin company. For an appointment, press 1 or say appointment. "
                   "For stock and prices, press 2 or say inventory. For general questions, press 3 or say questions. "
                   "To speak to someone, press 4 or say agent.",
           "LexV2Bot": {"AliasArn": "${menu_bot_alias_arn}"}},
          "msg-menu-fallback", {NO_MATCH: "msg-error"},
          [("BookAppointment", "intent-appointment"), ("Inventory", "intent-inventory"),
           ("GeneralQuestion", "intent-faq"), ("SpeakToAgent", "intent-agent"),
           ("FallbackIntent", "msg-menu-fallback")])
    f.say("msg-menu-fallback", "Sorry, I didn't catch that. I'll connect you to our virtual assistant.",
          "intent-faq", "intent-faq")
    f.attrs("intent-appointment", {"Intent": "appointment"}, "ai-agent", "ai-agent")
    f.attrs("intent-inventory", {"Intent": "inventory"}, "ai-agent", "ai-agent")
    f.attrs("intent-faq", {"Intent": "faq"}, "ai-agent", "ai-agent")
    f.attrs("intent-agent", {"Intent": "speak_to_agent"}, "agent-hours-check", "agent-hours-check")

    # AI agent. If the caller asks for a person, or the bot errors, hand off.
    f.add("ai-agent", "ConnectParticipantWithLexBot",
          {"Text": "You're through to our virtual assistant. How can I help you today?",
           "LexV2Bot": {"AliasArn": "${ai_bot_alias_arn}"}},
          "ai-resolved", {NO_MATCH: "handoff-hours-check"},
          [("SpeakToAgent", "handoff-hours-check")])
    f.attrs("ai-resolved", {"AiResolved": "true"}, "msg-goodbye", "msg-goodbye")
    f.say("msg-goodbye", "Thank you for calling. Goodbye.", "hang-up", "hang-up")

    # Escalation (in hours only).
    f.compare("handoff-hours-check", "$.Attributes.InHours", "true", "escalate", "msg-no-escalation")
    f.compare("agent-hours-check", "$.Attributes.InHours", "true", "escalate", "msg-agent-closed")
    f.say("msg-no-escalation",
          "Our team is not available right now. Our opening hours are Monday to Friday, 8 am to 5 pm. "
          "Please call back then. Goodbye.", "hang-up", "hang-up")
    f.say("msg-agent-closed",
          "Our team is not available right now. Our opening hours are Monday to Friday, 8 am to 5 pm. "
          "Please call back then. Goodbye.", "hang-up", "hang-up")
    f.attrs("escalate", {"Escalated": "true"}, "msg-escalate", "msg-escalate")
    f.say("msg-escalate", "Please hold while I transfer you to a member of our team.",
          "transfer-to-phone", "transfer-to-phone")
    f.add("transfer-to-phone", "TransferParticipantToThirdParty",
          {"ThirdPartyPhoneNumber": "${escalation_phone_number}", "ThirdPartyConnectionTimeLimitSeconds": "30",
           "ContinueFlowExecution": "False"},
          "hang-up", {"ConnectionTimeLimitExceeded": "msg-transfer-failed", NO_MATCH: "msg-transfer-failed",
                      "CallFailed": "msg-transfer-failed"})
    f.say("msg-transfer-failed", "Sorry, we couldn't connect you. Please try again later. Goodbye.",
          "hang-up", "hang-up")

    f.say("msg-error", "Sorry, something went wrong. Please try again later. Goodbye.", "hang-up", "hang-up")
    f.disconnect("hang-up")
    return f


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, flow in (("announcement-module", announcement_module()),
                       ("repeat-caller-module", repeat_caller_module()),
                       ("main-flow", main_flow())):
        (OUT / f"{name}.json.tftpl").write_text(flow.render(name))
        print("wrote", name)


if __name__ == "__main__":
    sys.exit(main())
