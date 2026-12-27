# Runbook: getting the contact centre deployed

Follow the steps in order. Each step says what it does, why, exactly how, and how to check it worked.
Design context is in [`HLD.md`](HLD.md). Pipeline reference is in [`CICD.md`](CICD.md).

**Before you start you need**
- Access to the AWS account with permission to create IAM roles, S3, KMS and DynamoDB (an administrator is simplest).
- Owner access to the GitHub repo `nialmajeed/Connect-coin`.
- Your escalation phone number in international format with no spaces, for example `+447700900123`.

**Do not merge pull request #1 until step 4.** Merging earlier starts the deploy workflow before it can succeed.

---

## Step 1. Create the AWS foundations (bootstrap)

**What:** Creates a bucket and lock table that hold Terraform's record of what it built, a KMS key that encrypts them, and the IAM roles GitHub uses to sign in to AWS.
**Why:** The pipeline runs on GitHub's servers, which remember nothing between runs. Terraform needs a shared record, and GitHub needs a safe way into AWS without stored passwords. This must exist before the pipeline can run, so you create it once by hand.

### 1a. Open CloudShell
1. Sign in to the AWS console.
2. In the top-right region menu, choose **Europe (London) eu-west-2**.
3. Click the **CloudShell** icon (`>_`) in the top bar. Wait for a prompt to appear (about a minute the first time).

### 1b. Install Terraform in CloudShell
```
curl -sSLO https://releases.hashicorp.com/terraform/1.9.8/terraform_1.9.8_linux_amd64.zip
mkdir -p ~/bin && unzip -o terraform_1.9.8_linux_amd64.zip -d ~/bin
export PATH=$HOME/bin:$PATH
terraform version
```
You should see `Terraform v1.9.8`. If you open a new CloudShell session later, run the `export PATH=...` line again.

### 1c. Get the bootstrap files into CloudShell
The files are on the PR branch `add-contact-centre-terraform` until you merge. You need `bootstrap/main.tf` and `bootstrap/github_oidc.tf`.

*Option A, upload (no token needed):*
1. On GitHub, switch to the branch `add-contact-centre-terraform`, open each file in `bootstrap/`, click **Download raw file** (or the download icon).
2. In CloudShell choose **Actions > Upload file** and upload both.
3. Then run:
   ```
   mkdir -p bootstrap && mv main.tf github_oidc.tf bootstrap/
   ```

*Option B, clone (needs a token because the repo is private):*
1. On GitHub: **Settings (your profile) > Developer settings > Personal access tokens > Fine-grained tokens > Generate new token**. Give it access to only `Connect-coin`, with **Contents: Read-only**, and a short expiry.
2. In CloudShell:
   ```
   git clone --branch add-contact-centre-terraform https://github.com/nialmajeed/Connect-coin.git
   ```
   When asked, enter your GitHub username, and paste the token as the password.

### 1d. Check for an existing GitHub login provider
```
aws iam list-open-id-connect-providers
```
If the output contains `token.actions.githubusercontent.com`, use `-var create_github_oidc_provider=false` in the next command. If the list is empty, don't.

### 1e. Apply
```
cd bootstrap        # or Connect-coin/bootstrap if you cloned
terraform init
terraform plan -var github_repository=nialmajeed/Connect-coin
```
Read the plan. It should show about 16 resources to add and none to change or destroy: a KMS key and alias, an S3 bucket with its settings, a DynamoDB table, the GitHub provider (unless you skipped it), and three IAM roles with policies. Then:
```
terraform apply -var github_repository=nialmajeed/Connect-coin
```
Type `yes` when asked.

### 1f. Save the results
```
terraform output
```
Copy these five values somewhere (a text file is fine, none are secret):
`state_bucket`, `lock_table`, `state_kms_key_arn`, `github_plan_role_arn`, and `github_deploy_role_arns` (it has a `dev` and a `prod` entry).

Also download `terraform.tfstate` from the bootstrap folder (**Actions > Download file** in CloudShell, path `bootstrap/terraform.tfstate`) and keep it safe. You need it if you ever change the bootstrap. CloudShell storage is deleted after about 120 days of no use.

**Check it worked:** `aws s3 ls | grep tfstate` shows the bucket, and `aws iam list-roles --query "Roles[?contains(RoleName,'github')].RoleName"` lists three roles.

---

## Step 2. Configure GitHub

**What and why:** Tells the pipeline where the AWS pieces are, adds the prod approval gate, and stores your phone number as a secret. All of it is in the repo's **Settings** tab.

### 2a. Environments
1. **Settings > Environments > New environment**, name it `dev`, click **Configure environment**. Leave the defaults.
2. Create another named `prod`. On its page tick **Required reviewers**, search for and add your own username, then **Save protection rules**. Leave "Prevent self-review" unticked (you're the only reviewer).
3. On `prod`, under **Deployment branches and tags**, choose **Selected branches and tags**, then add `main`.

If **Required reviewers** is missing or greyed out, your plan doesn't support it for private repos. Stop and tell me. Without it the approval gate does nothing.

### 2b. Repository variables
**Settings > Secrets and variables > Actions > Variables tab > New repository variable.** Add each:

| Name | Value |
|---|---|
| `AWS_REGION` | `eu-west-2` |
| `AWS_PLAN_ROLE_ARN` | `github_plan_role_arn` |
| `TF_STATE_BUCKET` | `state_bucket` |
| `TF_LOCK_TABLE` | `lock_table` |
| `TF_STATE_KMS_KEY_ARN` | `state_kms_key_arn` |

### 2c. Environment variables
**Settings > Environments > `dev` > Environment variables > Add environment variable.** Name `AWS_DEPLOY_ROLE_ARN`, value is the `dev` ARN from `github_deploy_role_arns`. Repeat on `prod` with the `prod` ARN. Check you didn't swap them: the role name ends in `-dev` or `-prod`.

### 2d. Secret
**Settings > Secrets and variables > Actions > Secrets tab > New repository secret.** Name `ESCALATION_PHONE_NUMBER`, value for example `+447700900123`.

**Check it worked:** The Variables tab shows five repository variables, each environment shows `AWS_DEPLOY_ROLE_ARN`, and the Secrets tab shows `ESCALATION_PHONE_NUMBER`.

---

## Step 3. Provider lock files (recommended, can wait)

**What:** A `.terraform.lock.hcl` file pins the exact AWS provider versions.
**Why:** Keeps your laptop and the pipeline on the same versions. The pipeline works without it, so you can skip this now and do it after the first successful deploy, or ask me to walk you through it.

*How (CloudShell, using the clone from step 1c Option B and a token with **Contents: Read and write**):*
```
cd Connect-coin
for env in dev prod; do
  (cd envs/$env && terraform init -backend=false && \
   terraform providers lock -platform=linux_amd64 -platform=darwin_arm64 -platform=darwin_amd64 -platform=windows_amd64)
done
git add envs/*/.terraform.lock.hcl
git -c user.name="You" -c user.email="you@example.com" commit -m "Add provider lock files"
git push
```

---

## Step 4. Merge and deploy

**What and why:** Merging to `main` starts the deploy workflow: checks, a plan for each environment, apply dev, then wait for you before prod. You approve production after seeing exactly what it will change.

1. Open pull request #1. If the **Plan dev** and **Plan prod** checks failed earlier (they fail before step 2), open the **Checks** tab and choose **Re-run failed jobs**. Wait until all checks are green.
2. Optional but recommended: **Settings > Branches > Add branch protection rule** for `main`. Require a pull request and require the checks `CI passed`, `Plan dev` and `Plan prod`.
3. Click **Merge pull request**, then **Confirm merge**.
4. Open the **Actions** tab, choose the **Deploy** run, and watch. The dev apply can take 15 to 30 minutes because Connect and the CloudFormation stack are slow to create.
5. When the run shows a yellow **Waiting** banner, scroll to the bottom of the run page and open the **Plan: prod** summary. Check:
   - The plan says "to add" with a number, and "0 to destroy" on the first run.
   - Nothing unexpected is listed (for example no resources outside the `coinco-prod-` names).
6. If it looks right, click **Review deployments**, tick `prod`, and click **Approve and deploy**. If you only want to test, click **Reject** instead, and prod isn't built.

---

## Step 5. Fix any errors

**What and why:** Parts of the design have never run against AWS (the contact flows, the Amazon Q in Connect and Lex setup, phone number availability). The first dev deploy is the real test. A failure here is expected, and I fix the code from the log.

**How to find the error:**
1. **Actions** tab > the failed run > the job with the red cross (for example **Apply dev**).
2. Expand the red step and find the first line starting with `Error:`. Copy about 20 lines around it.
3. Paste it to me in chat.

**What the common errors mean:**
| Error mentions | Likely cause |
|---|---|
| `AccessDenied` or `not authorized` | A role is missing a permission, or the wrong role ARN was set in step 2 |
| `no phone number` or `not available` | No UK number available to claim right now |
| `InvalidContactFlow` or "content" | A flow block was rejected. I rebuild that block |
| CloudFormation `ROLLBACK` or `CREATE_FAILED` | Q in Connect or Lex setting rejected. In the CloudFormation console open the stack **Events** tab and copy the first `CREATE_FAILED` reason |
| `credentials` or `OIDC` | Step 1 or 2 values wrong. Check the role ARNs and the repo name `nialmajeed/Connect-coin` |

Re-running is safe. Terraform records what it already created, and continues from there. After I push a fix, merge it and the workflow runs again.

---

## Step 6. Test the contact centre (dev)

**What and why:** A successful deploy only proves the resources exist. This proves the call journey works.

### 6a. Find your number and sign in
1. AWS console > **Amazon Connect** > instance **coinco-dev**. The number is under **Channels > Phone numbers** (or in the instance's Connect admin site under **Channels > Phone numbers**).
2. To open the Connect admin site without a password, choose **Login for emergency access** on the instance page. The sample users' passwords are not shown in the pipeline, so use this or reset passwords under **Users > User management**.

### 6b. Add an announcement
1. **API Gateway** console > the API named `coinco-dev-announcement-api` > **Stages > v1**. Copy the **Invoke URL**.
2. **API keys** > `coinco-dev-announcement-api-key` > **Show**. Copy the key.
3. From any terminal:
   ```
   curl -X POST "<invoke-url>/announcements" \
     -H "x-api-key: <key>" -H "Content-Type: application/json" \
     -d '{"text":"This week only, ten percent off silver bullion."}'
   ```
   A `201` response means it worked.

### 6c. Test calls
Calls cost money. Keep them short.

| Test | How | Expected |
|---|---|---|
| Announcement | Call in or out of hours | You hear the announcement before the menu |
| Menu | Say or press 1, 2, 3 | You reach the virtual assistant |
| AI answers | Ask "What are your opening hours?" or "Do you buy silver coins?" | An answer based on the sample knowledge base |
| Escalation in hours (8am to 5pm Mon-Fri, London) | Press 4, or say "speak to a person" | Your escalation phone rings |
| Out of hours | Call in the evening or weekend and press 4 | A message saying the team is closed, no transfer |
| Repeat caller | Call 10 times within an hour from one phone | The 10th call hears "We have received a lot of calls from this number. Please call back later." |

To reset a blocked number: DynamoDB console > table `coinco-dev-repeat-callers` > delete your number's row.

### 6d. Where to look when something is wrong
- **Flow logs:** CloudWatch > Log groups > `/aws/connect/coinco-dev`.
- **Lambda logs:** CloudWatch log groups named `/aws/lambda/coinco-dev-...`.
- Tell me what you heard and what the logs say, and I'll adjust.

---

## Follow-ups (when you're ready)

**Q7. Share the data lake with another account.** In the AWS console click your account name (top right) to see another account's 12-digit ID. Send it to me. I'll set `share_with_account_id` through a pull request.

**Q8. QuickSight dashboards.**
1. QuickSight console > **Sign up**, choose an edition, and finish the subscription (paid).
2. **Manage QuickSight > Security & permissions**: allow access to **Amazon Athena** and **Amazon S3** (the `coinco-dev-...-data-lake` and `...-athena-results` buckets). Because the data is KMS-encrypted, the QuickSight role also needs access to the `coinco-dev-connect` key.
3. **Manage QuickSight > Users**: find your user and note its ARN (`arn:aws:quicksight:...:user/default/<name>`). Send it to me and I'll set `quicksight_principal_arn`.

**Real knowledge base content.** Replace the four files in `modules/ai_agent/sample_kb/` with your real prices, policies and FAQs. Plain text, short clear sections. Commit them through a pull request. The knowledge base re-syncs on its daily schedule, so changes can take up to a day to appear.

**Tighten permissions later.** The apply roles default to AdministratorAccess. Ask me to replace it with a scoped policy once the deployment is stable.
