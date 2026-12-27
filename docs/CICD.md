# CI/CD with GitHub Actions

## What runs and when
| Workflow | Trigger | What it does |
|---|---|---|
| `ci.yml` | pull request, push to `main` | `terraform fmt -check`, `terraform validate` (bootstrap, dev, prod), TFLint (with the AWS ruleset), Trivy misconfiguration scan (fails on HIGH or CRITICAL), Trivy secret scan, Lambda unit tests, check that the flow templates match `scripts/build_flows.py` |
| `plan.yml` | pull request touching `modules/` or `envs/` | Read-only `terraform plan` for dev and prod, shown in the job summary. Nothing is applied. |
| `deploy.yml` | push to `main`, or run manually | CI gate, then plan for dev and prod, apply dev, **wait for approval**, apply prod. Each apply uses the saved plan that was planned in the same run. |

## Gates
1. **Pull request checks:** make `CI passed` and the two `Plan` jobs required status checks on `main` (Settings > Branches > branch protection). Require a pull request review and block direct pushes.
2. **Dev:** applies automatically after the checks pass on `main`.
3. **Prod:** the `prod` GitHub environment has required reviewers (Settings > Environments > prod > Required reviewers). The apply job pauses until one approves. Optionally add a wait timer and restrict it to the `main` branch.
4. **AWS side:** the prod apply role can only be assumed by jobs running in the `prod` environment (see `bootstrap/github_oidc.tf`), so the approval can't be skipped.

## One-time setup
1. In `bootstrap/`, apply with `github_repository = "<owner>/<repo>"`. Set `create_github_oidc_provider = false` if the account already has a GitHub OIDC provider.
2. Create the GitHub environments `dev` and `prod`. Add required reviewers to `prod`.
3. Repository **variables** (Settings > Secrets and variables > Actions > Variables):
   - `AWS_REGION` (eu-west-2)
   - `AWS_PLAN_ROLE_ARN` (output `github_plan_role_arn`)
   - `TF_STATE_BUCKET`, `TF_LOCK_TABLE`, `TF_STATE_KMS_KEY_ARN` (bootstrap outputs)
4. Environment **variables**: `AWS_DEPLOY_ROLE_ARN` on `dev` and on `prod` (output `github_deploy_role_arns`).
5. Repository **secret**: `ESCALATION_PHONE_NUMBER` (E.164, for example +447700900123).
6. Run `terraform init` locally once and commit the generated `.terraform.lock.hcl` files in each `envs/*` folder, so CI uses the same provider versions.

## Notes
- No AWS keys are stored in GitHub. Jobs get short-lived credentials through OpenID Connect.
- Pull requests from forks skip the plan jobs, because they get no AWS access.
- The saved plan files contain secret values (for example the escalation number). The artifacts are repository-private and deleted after one day.
- The apply roles default to `AdministratorAccess` so the first deployment works. Replace `deploy_policy_arn` with a scoped policy once the set of services is stable.
- The plan role is read-only, so the plan jobs run with `-lock=false`. Apply takes the state lock.
- Actions are pinned to major versions and kept current by Dependabot. For stricter supply-chain control, pin them to commit SHAs.
- If dev and prod move to separate AWS accounts, run `bootstrap` in each account and give each GitHub environment its own role ARN and state variables.
