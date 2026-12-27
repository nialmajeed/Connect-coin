# coin-connect

Terraform for an Amazon Connect contact centre for a coin company. Region `eu-west-2` (London).

Design and next steps: `docs/HLD.md`. How to deploy: `docs/RUNBOOK.md`.

Read first: `requirements.md` (what and why), `naming-conventions.md`, `.kiro/steering/` (rules for future changes).

## What gets built
- Connect instance (Connect-managed users), UK phone number, business hours (Mon-Fri 08:00-17:00 Europe/London), queues, routing profile, 4 security profiles, sample users (dev).
- `main-flow`: announcement module, repeat caller module, hours check, Lex IVR menu, AI agent (Amazon Q in Connect), escalation to a phone number in hours.
- Repeat caller Lambda and DynamoDB table (limits are variables: window, max calls, block time).
- Announcement Lambdas, DynamoDB table and an API Gateway protected by an API key.
- Knowledge base bucket with sample files, Q in Connect assistant, Lex bots (CloudFormation).
- Data pipeline: Kinesis, Firehose, S3 data lake, Glue, Athena, Lake Formation. QuickSight dashboard when an owner is supplied.

## Layout
```
bootstrap/            state bucket and lock table (apply once)
envs/dev, envs/prod   per-environment root modules
modules/contact_centre  wires everything together
modules/<name>        one module per concern
scripts/build_flows.py  generates the contact flow JSON templates
tests/                offline Lambda tests
.github/workflows/    CI, plan and deploy pipelines
docs/CICD.md          pipeline setup and gates
```

## Deploy
Needs Terraform >= 1.6, AWS CLI v2 and credentials (the CLI is used for Lex V2 bot and phone number flow association).
```
cd bootstrap && terraform init && terraform apply
cd ../envs/dev
cp backend.hcl.example backend.hcl            # fill in the bootstrap outputs
cp terraform.tfvars.example terraform.tfvars  # set escalation_phone_number
terraform init -backend-config=backend.hcl
terraform plan
```
Check `plan` before `apply`. Nothing here has been applied to an AWS account yet.

## Using the announcement API
```
URL=$(terraform output -raw announcement_api_url)
KEY=$(terraform output -raw announcement_api_key)
curl -X POST "$URL/announcements" -H "x-api-key: $KEY" -H "Content-Type: application/json" \
  -d '{"text":"Spring sale on silver bullion this week."}'
curl "$URL/announcements" -H "x-api-key: $KEY"
```
`PUT /announcements/{id}` updates, `DELETE /announcements/{id}` removes. Fields: `text`, `active`, `startsAt`, `endsAt` (epoch seconds).

## CI/CD
GitHub Actions run formatting, validation, TFLint, Trivy and tests on every pull request, plan both environments, and deploy dev then prod after an approval gate. See `docs/CICD.md` for setup.

## Checks run
`terraform fmt`, `terraform validate` (dev, prod, bootstrap), flow graph checks in `build_flows.py`, and `python3 -m unittest discover -s tests`.

## Not yet verified (needs a real AWS account)
- Contact flow JSON: the API validates it at apply time. If a block is rejected, build that block in the Connect editor, export it, and update `scripts/build_flows.py`.
- Amazon Q in Connect, AppIntegrations and Lex CloudFormation properties (`modules/ai_agent/template.yaml`).
- Whether UK DID numbers are available to claim, and Amazon Q in Connect availability in the chosen region.
- How the AI agent hands back control. The flow treats any outcome other than "speak to a person" as resolved.

## Manual steps and follow-ups
- QuickSight: subscribe the account, give QuickSight access to Athena, S3 and the KMS key, then set `quicksight_principal_arn`. (Q8)
- Data lake sharing: set `share_with_account_id` and, if needed, `lake_formation_admin_arns`. (Q7)
- Replace the sample knowledge base files in `modules/ai_agent/sample_kb/`.
- API Gateway access logs need the account-level CloudWatch role, then set `enable_api_access_logs = true`.
- `terraform.tfvars` holds the escalation number and is git-ignored.
