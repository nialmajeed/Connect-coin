# Coin Company Contact Centre: Requirements (APPROVED v1.0 (Q7 and Q8 open))

Status: draft for review. No Terraform has been written yet. Edit anything, then approve.

## 1. Overview
Amazon Connect contact centre for a company that buys, sells and values collectible and bullion coins. Built with Terraform. Phone (voice) channel only for v1.

## 2. Assumptions (please confirm or correct)
| # | Assumption | Why |
|---|-----------|-----|
| A1 | Region is **eu-west-2 (London)** | "EU-West" is ambiguous. Amazon Connect and Amazon Q in Connect are offered in London. Please verify Ireland (eu-west-1) availability before choosing it. |
| A2 | Business timezone is **Europe/London** | Matches London. Change if the company is in Ireland. |
| A3 | "Cow company" in the brief means **coin company** | Assumed typo. |
| A4 | Environments: `dev` and `prod`, same code, different tfvars | Small company. |
| A5 | Phone number: one inbound DID, country `GB`, type `DID` | Number availability must be checked in the console. |
| A6 | Identity management: **Connect-managed users** (no SSO) | Per brief. |
| A7 | Escalation number is the variable `escalation_phone_number`, set to your UK mobile in E.164 form (kept out of the repo) | Supplied by you. Kept in a git-ignored `terraform.tfvars`, not in committed code. Replace before production. |
| A8 | AI agent uses **Amazon Q in Connect** with an S3-backed knowledge base of sample files | Per brief ("AWS based"). |
| A9 | Remote state: S3 bucket + DynamoDB lock table (created by a bootstrap step) | Standard practice. |

## 3. Infrastructure
- Region per A1. Terraform >= 1.6, AWS provider ~> 5.x.
- Connect instance: Connect-managed identity, inbound and outbound calls enabled, Contact Lens, contact flow logs, early media.
- Encryption: one KMS key per environment for S3, DynamoDB, CloudWatch logs and Connect storage.
- No existing integrations.

## 4. Main flow journey
Entry: inbound phone number -> `main-flow`.

1. **Announcement module**: plays the current announcement, if one is active.
2. **Repeat caller module**: counts the call. If blocked, play the fallback message and disconnect.
3. **Hours check** (Mon-Fri 08:00-17:00 Europe/London; bank holidays are not handled in v1).
4. **IVR menu** (generic, voice-driven via Lex with DTMF fallback):
   1. Book an appointment (valuation, buy or sell)
   2. Ask about inventory (coin availability, prices)
   3. General questions / FAQs
   4. Speak to someone
5. **In hours**: options 1-3 go to the AI agent. If the AI agent cannot resolve the query, or the caller asks for a person, the call escalates to a human at the escalation phone number (A7). Option 4 escalates directly.
6. **Out of hours**: options 1-3 go to the AI agent with **no escalation**. Option 4 plays an out-of-hours message and ends the call.
7. Error branches in every block: play a generic error message and disconnect (or escalate in hours).

Escalation mechanism (as built): the main flow uses a **Transfer to phone number** block (30 second connect timeout) to call the escalation number, and the contact stays in Connect for reporting. A flow cannot route a call to a quick connect directly, so the escalation queue and phone quick connect are also created for agents to use from the Contact Control Panel later.

## 5. Repeat caller module
- Contact flow module `repeat-caller-module`, invoked from the main flow.
- Invokes Lambda `repeat-caller` with the caller's phone number (from `System.CustomerEndpoint.Address`).
- DynamoDB table `repeat-callers`:
  - Partition key: `PhoneNumber` (string)
  - Attributes: `NumberOfCalls` (number), `BlockedUntil` (epoch seconds, TTL attribute), `WindowStart` (epoch seconds)
- Logic (all values are Terraform variables, defaults shown):
  - `repeat_caller_window_seconds` = 3600. `repeat_caller_max_calls` = 10. `repeat_caller_block_seconds` = 3600.
  - The first call starts a window (`WindowStart`). Each call within the window increments `NumberOfCalls` atomically.
  - When `NumberOfCalls` >= `repeat_caller_max_calls` inside the window, set `BlockedUntil = now + block seconds` and return `blocked=true`.
  - Calls while `BlockedUntil` is in the future return `blocked=true` and are not counted.
  - A call after the window has ended (and not blocked) starts a new window with the count at 1.
- Blocked callers hear: "We have received a lot of calls from this number. Please call back later." The call then disconnects.
- Phone numbers are personal data. Store them as received, encrypted with KMS. A TTL on `ExpiresAt` removes stale rows after the window and block have passed.

## 6. Announcement module
- Contact flow module `announcement-module`, first step of the main flow.
- Lambda `announcement-reader` reads the active announcement from DynamoDB table `announcements` (key `AnnouncementId`, attributes `Text`, `Active`, `StartsAt`, `EndsAt`). Returns empty if none are active.
- Lambda `announcement-admin` creates, updates, lists and deletes announcements. It sits behind **API Gateway (REST)**, protected by an **API key** with a usage plan (throttling and quota). Access logging enabled.
  - Staff update announcements by calling the API (curl, Postman, or a small admin page later) with the key in the `x-api-key` header. They don't need AWS console access.
  - The key is a shared secret, so it is weaker than IAM or Cognito. It is output as a sensitive Terraform value and should be rotated if it leaks. Upgrading to Cognito later is a contained change.
- Announcement text is played with Connect text-to-speech.

## 7. AI agent
- Amazon Q in Connect assistant with a knowledge base backed by an S3 bucket (`knowledge-base`) holding sample files: FAQ, opening hours and appointment policy, sample inventory and pricing, grading guide.
- Integration through a Lex bot with the `AMAZON.QinConnectIntent`, so callers can speak to the AI agent in the flow.
- The sample content is fictional and will be replaced by real content.
- Terraform support for Q in Connect AI agents and prompts is limited. Parts may need `awscc`, `aws_cloudformation_stack` or CLI `local-exec` steps.

## 8. Analytics and logging
- Contact Lens conversational analytics (voice) enabled via flow blocks.
- Connect storage: call recordings, chat transcripts, exported reports and Contact Lens output in S3 (KMS-encrypted, lifecycle rules, public access blocked).
- Contact flow logs and Lex conversation logs to CloudWatch Logs (retention 90 days, configurable).
- Lambda and API Gateway logs to CloudWatch Logs.
- Data streaming and analytics are in section 8a.

## 8a. Data streaming, data lake and QuickSight
Pipeline:
1. Connect streams **contact trace records** and **agent events** to Kinesis Data Streams.
2. Kinesis Data Firehose delivers gzip JSON lines to an S3 data lake bucket (KMS-encrypted, partitioned by `dt=yyyy-MM-dd`). Parquet conversion is a later optimisation.
3. DynamoDB `repeat-callers` data reaches the lake through a DynamoDB stream to Firehose (change events), so repeat caller activity can be reported. Phone numbers are hashed (HMAC-SHA256 with a salt held in Secrets Manager, in a Firehose transform Lambda) before they reach the lake.
4. **AWS Glue**: database, tables, and crawler or partition projection. **Athena** workgroup for queries.
5. **Lake Formation** governs access to the database. **AWS RAM** resource sharing is set up so a second account can be granted read access to the shared catalog resources. The target account ID is a variable, left empty by default (Q7).
6. **QuickSight**: data source (Athena), datasets, and one analysis and dashboard with three views:
   - **Repeat caller activity**: calls per hashed number, blocked calls per day, peak hours.
   - **Problem resolution**: contacts resolved by the AI agent versus escalated, by IVR intent, and average handling time.
   - **Escalation**: escalations by hour and by intent, answered versus abandoned, in-hours versus out-of-hours.
- The main flow sets contact attributes (`Intent`, `AiResolved`, `Escalated`, `Blocked`, `InHours`) so these views can be built from CTRs.
- QuickSight needs an account subscription (a manual, paid step). Terraform can create the data sources, datasets and dashboard once it exists. If dashboard definitions can't be fully expressed in Terraform, I'll use a CloudFormation template or the CLI.

## 9. Security profiles
| Profile | Intended for | Summary |
|---|---|---|
| Admin | IT / owner | Full access to users, routing, flows, analytics |
| Manager | Team lead | Dashboards, historical metrics, recordings, user and routing profile view and edit, no flow editing |
| Agent | Staff taking calls | Contact Control Panel, own metrics, quick connects |
| QualityAnalyst | QA / compliance | Recordings and Contact Lens read-only, historical metrics |
Users: one sample user per profile in `dev` only, with placeholder emails.

## 10. Identity and access
- No SSO. Connect-managed users. Passwords set by admin at creation, user prompted to change.
- Terraform deploys use an IAM role. No access keys in code.

## 11. Out of scope for v1
Chat, email and task channels, outbound campaigns, CRM integration, Cases, real knowledge-base content, voicemail, UK bank holiday handling.

## 12. Decisions (answered)
- Repeat caller limit is a 1 hour window, all values variables.
- Announcement API uses an API key.
- CloudFormation and CLI steps are allowed where Terraform can't do it.
- Bank holidays are not handled.
- Data streaming, Glue, data lake, Lake Formation, RAM sharing and QuickSight views are in scope.
- Escalation number is your UK mobile.

## 13. Open questions
- **Q7 (FOLLOW UP)** Which AWS account should the data lake be shared with through RAM (account ID or AWS Organization)? I'll leave it empty and disabled until you say.
- **Q8 (FOLLOW UP)** Do you already have a QuickSight subscription in the account? Which edition, and which QuickSight user or group should own the dashboards?
- **Q9 (CONFIRMED)** Escalation rings a single number through a queue and quick connect.
