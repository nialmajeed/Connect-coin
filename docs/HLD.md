# High-Level Design: Coin Company Contact Centre

> Living document. Update it in the same pull request as any change to the design (see `.kiro/steering/documentation.md`).
> Last updated: initial version. Status: designed and validated offline, **not yet deployed to AWS**.

Step-by-step instructions to deploy: [`RUNBOOK.md`](RUNBOOK.md).
Related: [`requirements.md`](../requirements.md) (what was asked), [`naming-conventions.md`](../naming-conventions.md), [`docs/CICD.md`](CICD.md) (pipeline setup), [`README.md`](../README.md).

## 1. Summary
An Amazon Connect contact centre for a coin company, built with Terraform in `eu-west-2` (London). Callers dial a UK number and pass through an announcement, a repeat caller check and an in-hours check. An IVR menu then sends them to an AI agent that answers from a knowledge base. In hours, a caller can be escalated to a person's phone. Call data flows into a data lake for QuickSight reporting.

## 2. System context
```mermaid
flowchart LR
    caller([Caller]) -->|phone call| connect[Amazon Connect<br/>main-flow]
    connect --> lex[Lex bots<br/>IVR menu, AI agent]
    lex --> q[Amazon Q in Connect<br/>knowledge base]
    q --> kb[(S3 knowledge<br/>base files)]
    connect --> rc[Repeat caller Lambda]
    rc --> rcdb[(DynamoDB<br/>repeat-callers)]
    connect --> ann[Announcement reader Lambda]
    ann --> anndb[(DynamoDB<br/>announcements)]
    staff([Staff]) -->|API key| apigw[API Gateway]
    apigw --> admin[Announcement admin Lambda]
    admin --> anndb
    connect -->|in hours, escalation| phone([Escalation phone])
    connect -->|contact records,<br/>agent events| lake[Data pipeline]
    rcdb -->|change events| lake
    lake --> qs[QuickSight<br/>optional]
```

## 3. Call flow (`main-flow`)
```mermaid
flowchart TD
    start([Inbound call]) --> setup[Set voice, logging,<br/>recording and Contact Lens]
    setup --> ann[Announcement module]
    ann --> rep{Repeat caller<br/>module}
    rep -->|blocked| blocked[Play 'too many calls'<br/>message, hang up]
    rep -->|ok| hours{In hours?<br/>Mon-Fri 08:00-17:00<br/>Europe/London}
    hours --> menu[IVR menu via Lex<br/>1 appointment, 2 inventory,<br/>3 questions, 4 speak to someone]
    menu -->|1, 2, 3, or unrecognised| ai[AI agent<br/>Lex + Amazon Q in Connect]
    menu -->|4| agentcheck{In hours?}
    ai -->|answered| bye[Goodbye, hang up]
    ai -->|asks for a person<br/>or error| handoff{In hours?}
    handoff -->|yes| escalate
    handoff -->|no| closed[Closed message, hang up]
    agentcheck -->|yes| escalate[Transfer to escalation<br/>phone number, 30s timeout]
    agentcheck -->|no| closed
    escalate -->|fails| failed[Apology, hang up]
```
Contact attributes set on every call, used for reporting: `Intent`, `InHours`, `Escalated`, `AiResolved`, `Blocked`.

**Repeat caller rule:** calls are counted per number in a rolling window (default 1 hour). The call that brings the count to the limit (default 10) is blocked, and the number stays blocked for the block period (default 1 hour). If the check fails, the caller is let through. Window, limit and block time are Terraform variables.

**Announcement:** a Lambda returns the newest active announcement (active flag, start and end times). Staff manage announcements through the API with an API key.

## 4. Components
| Area | Module | What it creates |
|---|---|---|
| Composition | `modules/contact_centre` | Wires all modules together for one environment |
| Encryption | `modules/kms` | One KMS key per environment, rotation on |
| Connect | `modules/connect_core` | Instance (Connect-managed users), UK phone number, hours, queues, routing profile, quick connect, 4 security profiles, sample users (dev), storage for recordings and reports |
| Flows | `modules/contact_flows` | `main-flow`, announcement module, repeat caller module, Lambda and Lex associations (CLI), phone number to flow link (CLI) |
| Repeat caller | `modules/repeat_caller` | DynamoDB table, Lambda |
| Announcements | `modules/announcements` | DynamoDB table, reader and admin Lambdas, REST API, API key and usage plan |
| AI agent | `modules/ai_agent` | Knowledge base bucket with sample files, CloudFormation stack for Q in Connect and two Lex bots |
| Data pipeline | `modules/data_lake` | Kinesis streams, Firehose, hashing Lambda, S3 data lake, Glue, Athena, Lake Formation |
| Reporting | `modules/quicksight` | Data source, 3 datasets, 1 dashboard (off until an owner is set) |
| Shared | `modules/s3_bucket`, `modules/lambda_function` | Hardened bucket and Lambda building blocks |
| Backend | `bootstrap/` | State bucket, lock table, KMS key, GitHub OIDC roles |

Security profiles: admin, manager, agent, quality-analyst. Naming follows `<org>-<env>-<component>`, for example `coinco-dev-main-flow`.

## 5. Data pipeline
```mermaid
flowchart LR
    connect[Connect] -->|contact trace records| k1[Kinesis ctr]
    connect -->|agent events| k2[Kinesis agent-events]
    ddb[(repeat-callers table)] -->|streaming destination| k3[Kinesis repeat-caller]
    k1 --> fh[Firehose]
    k2 --> fh
    k3 --> fh
    fh --> tf[Lambda: hash phone numbers<br/>HMAC-SHA256 with salt<br/>in Secrets Manager]
    tf --> s3[(S3 data lake<br/>gzip JSON, dt=yyyy-MM-dd)]
    s3 --> glue[Glue tables<br/>partition projection]
    glue --> athena[Athena workgroup]
    athena --> qs[QuickSight<br/>repeat callers, problem resolution,<br/>escalation]
    s3 -.optional share.-> lf[Lake Formation grant<br/>to another account via RAM]
```

## 6. Environments and deployment
- `envs/dev` and `envs/prod` are separate Terraform roots with separate state. They can share one AWS account (names are prefixed `coinco-dev-` and `coinco-prod-`) or use separate accounts.
- Dev has sample users, `force_destroy` on buckets, and no deletion protection. Prod has deletion protection and no sample users.

```mermaid
flowchart LR
    pr[Pull request] --> ci[CI: fmt, validate, TFLint,<br/>Trivy, tests, flow check]
    pr --> plan[Read-only plan<br/>dev and prod]
    ci --> merge{Merge to main}
    plan --> merge
    merge --> d1[CI gate, plan]
    d1 --> dev[Apply dev<br/>automatic]
    dev --> gate{{Prod approval<br/>required reviewers}}
    gate --> prod[Apply prod]
```
GitHub Actions authenticates to AWS with OpenID Connect (no stored keys). A read-only role does plans. Separate apply roles per environment can only be assumed by jobs in the matching GitHub environment, so the prod approval can't be bypassed.

## 7. Security and data handling
- KMS encryption on S3, DynamoDB, Kinesis, CloudWatch logs and Secrets Manager. The knowledge base bucket uses SSE-S3 so the Q in Connect integration can read it.
- S3 buckets block public access, require TLS, and have versioning.
- One IAM role per Lambda, scoped to specific tables and keys.
- Phone numbers are stored raw only in the repeat-callers table (needed for the check, expires by TTL). They are hashed before entering the data lake, and masked in Lambda logs.
- The announcement API uses an API key with throttling and a daily quota. This is weaker than IAM or Cognito.
- The escalation number is kept out of the repo: a git-ignored `terraform.tfvars` locally and a GitHub secret in CI. It still appears in the Terraform state and in saved plan files.

## 8. Key decisions
| Decision | Reason | Trade-off |
|---|---|---|
| eu-west-2 (London) | "EU-West" was ambiguous. London offers Connect and Q in Connect | Confirm availability for the account |
| Transfer-to-phone block for escalation, not a queue | Flows can't route to a quick connect. The call stays in Connect for reporting | Queue and quick connect exist but the flow doesn't use them |
| CloudFormation for Q in Connect and Lex | The Terraform AWS provider lacks these resources | A second tool, with its own state |
| AWS CLI (`local-exec`) for Lex V2 association and phone number to flow link | Provider gaps | Needs the AWS CLI where Terraform runs; not tracked in state |
| Flows generated by `scripts/build_flows.py` | Readable source, graph checks, auto layout | Flow edits go through the script, not the console |
| JSON (not Parquet) in the lake | Simpler, no schema for Firehose conversion | Larger and slower scans |
| API key for the announcement API | Requested by the owner | Shared secret |
| One apply role per environment, AdministratorAccess by default | Gets the first deployment working | Should be narrowed |

## 9. Status
| Area | Status |
|---|---|
| Terraform (all modules, dev, prod, bootstrap) | Written. Passes `fmt`, `validate`, TFLint, Trivy |
| Lambda logic | Unit tested offline (10 tests) |
| CI/CD workflows | Written. Pass `actionlint`. **Not run on GitHub yet** |
| Contact flow JSON | **Untested**. Connect validates it at apply time |
| Q in Connect and Lex CloudFormation | **Untested** |
| AWS deployment | **Not done**. No plan or apply has been run |
| QuickSight, data lake sharing | Off by default. Waiting on Q7 and Q8 |

## 10. Next steps
Owner = who acts. Tick items off and keep this list current.

**Get it deployed**
- [ ] Apply `bootstrap` in AWS (CloudShell is fine), with `github_repository=nialmajeed/Connect-coin`. *You*
- [ ] Create GitHub environments `dev` and `prod` (reviewers on `prod`). *You*
- [ ] Add repository variables, environment role variables and the `ESCALATION_PHONE_NUMBER` secret (see `docs/CICD.md`). *You*
- [ ] Commit provider lock files (`.terraform.lock.hcl`) for `envs/dev` and `envs/prod`. Recommended, can wait until after the first deploy. *You*
- [ ] Merge PR #1, watch the dev apply, and send any errors back. *You, then Kiro fixes*
- [ ] Approve the prod deployment once dev is healthy. *You*

**After the first deployment**
- [ ] Test a call end to end: announcement, repeat caller block (10 calls), menu options, AI answers, escalation in and out of hours. *You*
- [ ] Check the flows in the Connect editor. Fix any block Connect rejected. *Kiro*
- [ ] Confirm how the AI agent hands back control, and whether "resolved" is detected correctly. *Kiro*
- [ ] Replace the sample knowledge base files with real content. *You*
- [ ] Narrow the apply role's permissions from AdministratorAccess. *Kiro*

**Follow-ups**
- [ ] **Q7:** which account to share the data lake with. *You*
- [ ] **Q8:** QuickSight subscription, edition and owner. *You*
- [ ] Cost calculator in a separate repo. *Parked*
- [ ] Parquet conversion, bank holiday handling, voicemail. *Later*

## 11. Open questions
- Q7 Account to share the data lake with.
- Q8 QuickSight subscription and dashboard owner.

## 12. Change log
| Date | Change |
|---|---|
| Initial | Design, Terraform, flows, data pipeline, CI/CD and this document created |
| Runbook | Added `docs/RUNBOOK.md` with detailed deployment and test steps. Lock files marked as recommended, not required |
