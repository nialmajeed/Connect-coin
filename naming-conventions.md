# Naming Conventions (SAMPLE for review)

## Pattern
`<org>-<env>-<component>[-<detail>]`

- `org` = `coinco` (placeholder, replace with the company short name)
- `env` = `dev` | `prod`
- All lowercase, hyphen-separated. Max 40 characters where AWS limits apply.
- Connect instance alias: `coinco-<env>` (must be globally unique).

## Examples
| Resource | Name |
|---|---|
| Connect instance alias | `coinco-dev` |
| Contact flow (main) | `coinco-dev-main-flow` |
| Contact flow (sub-flow) | `coinco-dev-ivr-menu-flow` |
| Contact flow module | `coinco-dev-repeat-caller-module`, `coinco-dev-announcement-module` |
| Queue | `coinco-dev-general-queue`, `coinco-dev-escalation-queue` |
| Routing profile | `coinco-dev-agent-routing-profile` |
| Hours of operation | `coinco-dev-business-hours` |
| Quick connect | `coinco-dev-escalation-quick-connect` |
| Security profile | `coinco-dev-admin`, `-manager`, `-agent`, `-quality-analyst` |
| Lex bot | `coinco-dev-ivr-bot` |
| Lambda | `coinco-dev-repeat-caller`, `coinco-dev-announcement-reader`, `coinco-dev-announcement-admin` |
| DynamoDB table | `coinco-dev-repeat-callers`, `coinco-dev-announcements` |
| API Gateway | `coinco-dev-announcement-api` |
| S3 buckets | `coinco-dev-<account-id>-connect-storage`, `...-knowledge-base`, `...-tfstate` |
| KMS alias | `alias/coinco-dev-connect` |
| IAM roles | `coinco-dev-<lambda-name>-role` |
| CloudWatch log groups | `/aws/lambda/<function-name>`, `/coinco/dev/connect/flows` |

## Terraform code
- Resource local names: `snake_case`, singular, describe purpose (`aws_connect_queue.escalation`).
- Variables and outputs: `snake_case`, with `description` and `type` always set.
- Files per module: `main.tf`, `variables.tf`, `outputs.tf`, `versions.tf`.
- Flow templates: `flows/<name>.json.tftpl`.

## Tags (all resources)
| Key | Value |
|---|---|
| `Project` | `coin-contact-centre` |
| `Environment` | `dev` / `prod` |
| `Owner` | placeholder |
| `ManagedBy` | `terraform` |
| `CostCentre` | placeholder |
