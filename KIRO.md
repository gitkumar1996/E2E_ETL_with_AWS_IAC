# KIRO.md — Project Context for AI Assistants

Read this before working in this repository. It records intent, conventions,
decisions, and work done so far, so context survives across machines and sessions.

---

## 1. What this project is

An end-to-end attendance-status ETL pipeline on AWS, with Infrastructure-as-
Code and CI/CD built from scratch alongside it.

Functional goal: read employee, punch/swipe, organization, organization-level
settings, shift, leave, holiday-calendar and default-rule data, then compute a
per-employee, per-date attendance status (Present / Absent / Half Day /
Week-Off / Holiday / Leave / Birthday / Anniversary etc.).

Functional specifications live in `Attendance_System.md` (full spec) and
`System_Entities.md` (entity descriptions). Read those for business rules.

Pipeline components:

1. **Ingestion Lambda** (`src/code/lambda/ingestion/app.py`) — pulls a named
   CSV from a GitHub raw URL and writes to
   `s3://<bucket>/attendance/raw/dt=<YYYY-MM-DD>/<file>`, archiving an
   existing object first. Bucket/key/filename arrive via the event payload;
   no hard-coded bucket in the Lambda.
2. **Glue job** (`src/code/glue/scripts/`) — `app.py` entrypoint takes job
   parameters `JOB_NAME` and `bucket-name` (accessed as `args['bucket_name']`
   — `getResolvedOptions` converts hyphens to underscores in the returned
   dict). `transformations/import_files.py` reads the 8 input CSVs from
   `attendance/raw/dt=<today UTC>/`; `transformations/calculations.py` holds
   the staged attendance calculation logic. Output partitioned by
   `org_id`/`shift_date` at `attendance/output/`.
3. **Glue catalog** — database `attendance-system-<env>`, table
   `attendance-status`, EXTERNAL_TABLE over Parquet at
   `s3://<bucket>/attendance/output/`, hive-partitioned by org_id + shift_date.
4. **Step Functions** orchestration — JSONata state machine
   (`src/infra/modules/step-functions/orchestration.json`): 8 parallel Lambda
   ingestion tasks then a `.sync` Glue job run. The `.sync` integration means
   the state machine only goes green when the Glue run succeeds — never on
   mere invocation.
5. **EventBridge schedule** — not yet built; pending.

No VPC/subnet complexity.

---

## 2. Repository conventions

- Branch model: `main` is the long-lived branch. Feature branches → PR → merge
  to main. New feature work: always branch from main.
- Remote: `https://github.com/gitkumar1996/E2E_ETL_with_AWS_IAC.git`
- Layout: `src/code/` (application code), `src/infra/` (Terraform),
  `src/bootstrap/` (one-time OIDC setup scripts).
- Terraform structure: root-level `providers.tf`, `backend.tf`, `variables.tf`,
  `outputs.tf`, plus `main.tf` that ONLY contains module calls. One module per
  AWS service under `src/infra/modules/<service>/`, each with exactly three
  files: `variables.tf`, `main.tf`, `outputs.tf`.
- Resource naming: `<region>-<env>-<service_name>` for every resource. The
  user explicitly supplies service names; never invent one silently. Only
  agreed deviation: the TF state bucket drops env (environments are separated
  by state keys instead).
- IAM policies: always customer-managed (`aws_iam_policy` +
  `aws_iam_role_policy_attachment`), never inline. User corrected this once;
  do not regress.
- Critical variables (`aws_region`, `account_id`, `env`, bucket names) flow
  from GitHub Actions repository variables/secrets during CI, never committed.
- `.gitignore` excludes `.DS_Store`, `.terraform/`, tfstate files, zips,
  `build/`. `.terraform.lock.hcl` IS committed for CI reproducibility.

---

## 3. AWS landscape (account 766839612515, region ap-south-1)

**Buckets:**
- `ap-south-1-attendance-system-tf-001` — TF state bucket. Created and
  hardened via CLI (public-access block, versioning, AES-256, deny-non-TLS).
  NOT in TF state. Never touch or destroy manually.
- `ap-south-1-dev-attendance-system-001` — workload bucket (raw inputs,
  Glue artefacts, processed output). Managed by `modules/s3`. Has
  `force_destroy = true` so TF destroy handles versioned objects.
- `kumar-project-attendance-bucket`, `kumar-attendance-analytics-glue` — old
  buckets from prior manual setup. IGNORE, never reference.

**State layout:**
`s3://ap-south-1-attendance-system-tf-001/infra/terraform/<env>/terraform.tfstate`
Partial backend in `backend.tf`; bucket/key/region supplied at init via
`-backend-config` flags (CI uses repo variables; local uses explicit flags).

**OIDC bootstrap (outside TF):**
The GitHub Actions OIDC provider and deploy role are managed by
`src/bootstrap/setup_oidc.sh`, NOT by Terraform. This is intentional — the
pipeline needs these to exist before it can authenticate, creating a
chicken-and-egg problem if they were in TF state.

- OIDC provider: `arn:aws:iam::766839612515:oidc-provider/token.actions.githubusercontent.com`
- Deploy role: `ap-south-1-dev-github-actions-deploy-role`
  (`arn:aws:iam::766839612515:role/ap-south-1-dev-github-actions-deploy-role`)
- Trust subjects (GitHub appends numeric IDs to sub claims):
  - `repo:gitkumar1996/E2E_ETL_with_AWS_IAC:pull_request`
  - `repo:gitkumar1996/E2E_ETL_with_AWS_IAC:ref:refs/heads/main`
  - `repo:gitkumar1996@180855762/E2E_ETL_with_AWS_IAC@1516820204:pull_request`
  - `repo:gitkumar1996@180855762/E2E_ETL_with_AWS_IAC@1516820204:ref:refs/heads/main`
- `AdministratorAccess` attached; tighten when resource set stabilises.
- To re-run bootstrap: `cd src/bootstrap && bash setup_oidc.sh` (idempotent).
- For full teardown: run `terraform destroy` FIRST, then
  `cd src/bootstrap && bash teardown_oidc.sh`.

**GitHub numeric IDs** (needed for OIDC trust subjects):
- owner_id: `180855762` (gitkumar1996)
- repo_id: `1516820204` (E2E_ETL_with_AWS_IAC)

---

## 4. Terraform modules

`modules/iam` — service execution roles only (OIDC/deploy role is in bootstrap):
- Lambda execution role `ap-south-1-dev-data-ingestion-lambda-001-role-01`
  with managed policies `...-cloudwatch-policy` (CreateLogGroup account-wide,
  CreateLogStream/PutLogEvents scoped to the function's log group) and
  `...-s3-policy` (GetObject/PutObject/ListBucket on workload bucket + `/*`).
- Glue role `ap-south-1-dev-attendance-calculation-glue-etl-001-role-01` with
  managed policy `...-s3-policy` (GetObject/PutObject/DeleteObject/ListBucket
  on workload bucket + bare ARN for ListBucket) plus AWS-managed
  `AWSGlueServiceRole` and `AWSGlueConsoleFullAccess`.
- Step Functions role `ap-south-1-dev-etl-orchestration-001-role` with
  AWS-managed `AWSLambdaRole` and managed policy
  `...-001-glue-policy` (StartJobRun on `*` per user spec, plus
  GetJobRun/GetJobRuns/BatchStopJobRun scoped to job ARN for `.sync` polling).

`modules/s3` — workload bucket: BucketOwnerEnforced, versioning on,
AES-256 + bucket key, public-access block, deny-non-TLS policy,
`force_destroy = true`. Outputs: `data_bucket_name`, `data_bucket_arn`,
`raw_data_prefix = attendance/raw/`, `output_data_prefix = attendance/output/`,
`glue_artifact_s3_path`.

`modules/lambda` — ingestion Lambda `ap-south-1-dev-data-ingestion-lambda-001`
(python3.12, `app.lambda_handler`, 120s timeout, 128MB). Packaged at plan
time by `archive_file` from `src/code/lambda/ingestion` into
`src/infra/build/<name>.zip` (gitignored). `source_code_hash` drives redeploy.

`modules/glue` — Glue job `ap-south-1-dev-attendance-calculation-glue-etl-001`
(Glue 4.0, glueetl, python3, 2x G.1X, 60min timeout, 0 retries). Packaging:
`archive_file` zips `src/code/glue/scripts` → `src/infra/build/<name>.zip`;
zip uploaded to `artefacts/glue/<name>.zip` as `--extra-py-files`; `app.py`
uploaded separately to `artefacts/glue/<name>/app.py` as ScriptLocation (Glue
requires a .py file). Both S3 objects bind `etag` to source digest so content
changes surface as plan diffs — see artefact sync gotcha below. Zip excludes
`.DS_Store` via `excludes = [".DS_Store"]` (list attribute, not a block).
Step Functions passes `--bucket-name` and `--extra-py-files` explicitly per
run — Glue DefaultArguments are not relied on for script-facing args.

`modules/glue-catalog` — database `attendance-system-<env>`, table
`attendance-status`. EXTERNAL_TABLE, Parquet, partitioned by org_id (string)
and shift_date (date) in `partition_keys` block. 15 storage columns (org_id
and shift_date live in PartitionKeys, not data columns). Location:
`s3://<bucket>/attendance/output/`. Note: `aws_glue_catalog_table` takes no
`tags` argument; serde block is `ser_de_info` (not `serde_info`).

`modules/step-functions` — state machine `ap-south-1-dev-etl-orchestration-001`
(STANDARD). Definition built from `orchestration.json` via `templatefile`
injecting Lambda ARN, Glue job name, bucket, and `attendance/raw/` prefix.
Lambda appends `dt=<today UTC>/` at runtime. The `.sync` Glue resource
(`arn:aws:states:::glue:startJobRun.sync`) makes the execution wait for the
actual ETL outcome.

---

## 5. CI/CD

Three workflows in `.github/workflows/`:

**`tf-plan.yml`** — PR check only (trigger: `pull_request` → `main`).
Runs fmt-check → init → validate → plan. Posts plan output to job summary.
No artifact upload, no apply. Purpose: review what will change before merging.

**`tf-apply.yml`** — deploy (trigger: `push` → `main`, i.e. after PR merge).
Runs fmt-check → init → validate → plan → apply in ONE JOB on ONE RUNNER.
This is critical: `archive_file` builds zips into `src/infra/build/` at plan
time; splitting plan and apply across separate runners loses the build
directory and causes "no such file or directory" errors on apply.

**`tf-destroy.yml`** — manual only (`workflow_dispatch`). Requires typing
`"yes"` in the `confirm_destroy` input. Full destroy of all TF-managed
resources. Do NOT use this before running `teardown_oidc.sh` — destroy the
TF resources first, then teardown OIDC separately.

GitHub repository configuration required:
- Secret `AWS_ROLE_ARN`: full ARN of the OIDC deploy role
- Variable `AWS_REGION`: `ap-south-1`
- Variable `ENV`: `dev`
- Variable `TF_STATE_BUCKET`: `ap-south-1-attendance-system-tf-001`
- Variable `TF_STATE_KEY`: `infra/terraform/dev/terraform.tfstate`
- Variable `DATA_BUCKET_NAME`: `ap-south-1-dev-attendance-system-001`

OIDC note: `configure-aws-credentials@v4` requires explicit
`audience: sts.amazonaws.com`. Without it the action requests a token with
the wrong audience, AWS rejects the assumption even though the trust policy
is correct.

---

## 6. Known gotchas and rules (read before making changes)

1. **IAM policies must be managed, not inline.** Use `aws_iam_policy` +
   `aws_iam_role_policy_attachment`. Never `aws_iam_role_policy`.

2. **Artefact etag binding is mandatory.** `aws_s3_object` with only `source`
   set does not detect content changes (source is a static path string). Always
   bind: `etag = filemd5(...)` for plain files, `etag = data.archive_file.*.output_md5`
   for zips.

3. **Every importable package in a Glue zip needs `__init__.py`.** zipimport
   does not support namespace packages. `transformations/` and `utils/` both
   have `__init__.py`.

4. **`getResolvedOptions` converts hyphens to underscores.** `--bucket-name`
   becomes `args['bucket_name']` in the returned dict, not `args['bucket-name']`.

5. **Step Functions `.sync` needs more than `glue:StartJobRun`.** The polling
   integration also needs `glue:GetJobRun`, `glue:GetJobRuns`,
   `glue:BatchStopJobRun`. Without these the execution stalls.

6. **Glue DefaultArguments are not reliable when invoked via Step Functions.**
   Pass all script-facing arguments explicitly in the state machine's Arguments
   map, injected via `templatefile`.

7. **`aws_s3_object` delete-objects API rejects `VersionId: "null"` (the string).**
   For versioned bucket cleanup, use `aws s3 rb s3://bucket --force` or the
   AWS console "Empty bucket" button. The S3 module now has `force_destroy = true`
   to handle this automatically on `terraform destroy`.

8. **plan + apply must run on the same runner.** `archive_file` builds zips
   into `src/infra/build/` at plan time. If apply runs on a different runner,
   the build directory is gone and apply fails with "no such file or directory".
   `tf-apply.yml` runs both steps in a single job for this reason.

9. **GitHub OIDC sub claims include numeric IDs.** The actual sub is
   `repo:owner@<owner_id>/repo@<repo_id>:pull_request`, not the bare
   `repo:owner/repo:pull_request`. The trust policy must include both forms.

10. **`aws_glue_catalog_table` quirks:** takes no `tags` argument; serde block
    is `ser_de_info` not `serde_info`; partition columns go in `partition_keys`
    block, not in `storage_descriptor` columns.

11. **Terraform `replace()` is plain-string, not regex.** Use `trimsuffix()`
    for suffix stripping. Valid Glue worker type is `G.1X` not `G.1`.

---

## 7. How to work here (operational notes)

- New feature work: branch from `main`, PR back to `main`.
- Local Terraform commands (from repo root):
  ```bash
  terraform -chdir=src/infra init -input=false \
    -backend-config="bucket=ap-south-1-attendance-system-tf-001" \
    -backend-config="key=infra/terraform/dev/terraform.tfstate" \
    -backend-config="region=ap-south-1"
  terraform -chdir=src/infra fmt -recursive
  terraform -chdir=src/infra validate
  terraform -chdir=src/infra plan -input=false -var="env=dev" -var="aws_region=ap-south-1"
  terraform -chdir=src/infra apply -input=false -var="env=dev" -var="aws_region=ap-south-1"
  ```
- Verify AWS identity before anything AWS-touching:
  `aws sts get-caller-identity` — expect account `766839612515`, user `iam_kumar`.
- After any infra change: fmt → validate → plan (review) → apply → commit → push.
  Show plan summary before applying anything with destroys.
- The user drives pacing: confirm each step before moving on.

---

## 8. Work log (chronological)

- `2f552b5` — `feature/setup_iac` created; committed specs, src/code, infra skeleton, .gitignore.
- `bab9642` — TF root config + modules/iam with OIDC + deploy role; lock file committed.
- Buckets `ap-south-1-attendance-system-tf-001` and `ap-south-1-dev-attendance-system-001` created and hardened via CLI.
- Bootstrap apply: OIDC provider + deploy role created; dev state file written.
- `81ea66e` — backend comment updated to env-agnostic state bucket name.
- `ec79aab` — `modules/s3` added; workload bucket imported; settings applied.
- `e049223` — `modules/lambda` + ingestion Lambda role/policies; `archive_file` packaging; `hashicorp/archive` v2.8.1 added to lock.
- `e804c2c` — converted Lambda policies from inline to managed (user correction).
- `8fc11a9` — `modules/glue` + Glue role/policies; artefact upload with etag binding; `excludes = [".DS_Store"]`.
- `7f77634` — `modules/glue-catalog`; app.py output path fix (attendance/output/).
- `c7aa39d` — database renamed to `attendance-system-<env>`; partition_keys declared for org_id/shift_date; app.py partitionBy edit committed.
- `b6fc72b` — etag binding added to S3 objects; DS_Store excluded from zip.
- `5895b4b` — `modules/step-functions` + orchestration role/policies.
- `d355d27` — `__init__.py` added to utils/ and transformations/ (zipimport fix).
- `36d7e3c` — Step Functions passes `--bucket-name` and `--extra-py-files` per run.
- `b7f4bac` — app.py arg parsing restored; import_files.py derives today's UTC date.
- `14aaa5a` — `args['bucket_name']` key fix (hyphen→underscore); try/except wrapper added to main().
- `80cbbbc` — numeric-ID OIDC subjects added to trust policy.
- `1092b4d` — OIDC moved out of TF into `src/bootstrap/`; `force_destroy = true` on S3 bucket; all OIDC variables removed from TF; `github_repository` removed from provider default_tags.
- `616e37f` — Workflow redesign: `tf-plan` is PR-only check; `tf-apply` runs plan+apply in one job (fixes build directory loss across runners); debug steps removed.
- PR merged to `main`; `tf-apply` running on main to recreate all resources from scratch via pipeline.

## 9. Remaining work

- **EventBridge schedule** — not yet built. Needs: schedule name, cron expression, and the state machine ARN (available as a root output). Will require an EventBridge execution role with `states:StartExecution` permission.
- **MSCK REPAIR TABLE** — after each Glue run, partitions written to `attendance/output/` need to be registered in the catalog. Options: Athena `MSCK REPAIR TABLE attendance-status`, a Glue crawler, or a post-job Lambda trigger.
- **README.md** at repo root is still a placeholder.
- **Input date alignment** — the Glue job reads today's UTC partition. If the state machine runs after midnight UTC on the same calendar day the Lambdas ingested, the partition key will match. If there's a day boundary crossing, the run will read an empty partition. A `--input-date` argument passed from the state machine (set at execution time) would make this robust.
- **Permission tightening** — deploy role currently has `AdministratorAccess`. Scope down to the specific IAM/S3/Lambda/Glue/States/Events actions once the resource set stabilises.
