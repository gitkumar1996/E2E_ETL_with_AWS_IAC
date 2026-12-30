# KIRO.md — Project Context for AI Assistants

Read this before working in this repository. It records intent, conventions,
decisions, and work done so far, so context survives across machines and sessions.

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
   CSV from a GitHub raw URL and writes it to
   `s3://<bucket>/attendance/raw/dt=<YYYY-MM-DD>/<file>`, archiving an
   existing object first. Bucket/key/filename all arrive via the event
   payload, so the Lambda itself needs no hard-coded bucket.
2. **Glue job** (`src/code/glue/scripts/`) — `app.py` entrypoint takes job
   parameters `JOB_NAME` and `bucket-name`; `transformations/import_files.py`
   reads the 8 input CSVs; `transformations/calculations.py` holds the staged
   attendance calculation logic. Output is written back to S3.
3. **Glue catalog table** exposing the processed output (planned; the current
   app writes plain files, no catalog integration yet).
4. **Step Functions** orchestration — JSONata state machine
   (`src/infra/modules/step-functions/orchestration.json`): 8 parallel Lambda
   ingestion tasks (one per input CSV) followed by a `.sync` Glue job run.
5. **EventBridge schedule** triggering the state machine daily (planned).

No VPC/subnet complexity. IAM roles/policies exist in the AWS account from a
previous manual setup; the user reads them out and we bake them into TF.

## 2. Repository conventions

- Branch model: single long-lived branch `main`. All work happens on feature
  branches; a PR into main triggers CI. Current working branch:
  **`feature/setup_iac`** (keep committing there until the user raises the PR).
- Remote: `https://github.com/gitkumar1996/E2E_ETL_with_AWS_IAC.git` (same
  string is used as the OIDC trust scope).
- Layout: application code under `src/code/`, all Terraform under
  `src/infra/`.
- Terraform structure: root-level central files (`providers.tf`, `backend.tf`,
  `variables.tf`, `outputs.tf`) plus `main.tf` that ONLY contains module calls.
  One module per AWS service under `src/infra/modules/<service>/`, each with
  exactly three files: `variables.tf`, `main.tf`, `outputs.tf`. Reference
  implementation pattern the user liked:
  https://github.com/krohit-bkk/aws-de-tf-git-actions/blob/main/main.tf
- Resource naming convention: `<region>-<env>-<service_name>`, e.g.
  `ap-south-1-dev-github-actions-deploy-role`. The user explicitly supplies
  service names; never invent a name silently. Only agreed deviation: the TF
  state bucket drops the env segment because environments are separated by
  state keys instead.
- Critical variables (`aws_region`, `account_id`, `env`, bucket names) flow
  from GitHub Actions repository variables/secrets during CI, never from
  committed values.
- `.gitignore` excludes `.DS_Store`, `.terraform/`, tfstate files, zips;
  `.terraform.lock.hcl` IS committed for CI reproducibility.

## 3. AWS landscape (account 766839612515, region ap-south-1)

Buckets that exist and matter:

- `ap-south-1-attendance-system-tf-001` — TF state bucket. Created via CLI.
  Hardened: full public-access block, versioning on, AES-256 + bucket key,
  deny-non-TLS bucket policy. Deliberately NOT managed by the main TF state.
- `ap-south-1-dev-attendance-system-001` — workload data bucket (raw inputs,
  Glue artifact, processed outputs). Created via CLI, then imported into TF
  state and now fully managed by `modules/s3`.
- `kumar-project-attendance-bucket` — old hard-coded bucket from the previous
  setup. IGNORE; do not touch or reference it.
- `kumar-attendance-analytics-glue` — old Glue asset bucket. IGNORE; the Glue
  artifact is rebuilt from source by CI instead (see §5).

State layout: env-scoped keys under
`s3://ap-south-1-attendance-system-tf-001/infra/terraform/<env>/terraform.tfstate`.
The backend block in `backend.tf` is intentionally partial; bucket/key/region
are supplied via `-backend-config` at init (CI passes them from repo
variables; local one-time applies pass them on the command line).

OIDC bootstrap (Path A chosen: TF-managed, one-time local apply):

- Provider: GitHub Actions OIDC
  (`arn:aws:iam::766839612515:oidc-provider/token.actions.githubusercontent.com`),
  audience `sts.amazonaws.com`, placeholder thumbprint (AWS validates the
  GitHub CA chain itself).
- Deploy role: `ap-south-1-dev-github-actions-deploy-role`
  (`arn:aws:iam::766839612515:role/ap-south-1-dev-github-actions-deploy-role`),
  trust scoped to `repo:gitkumar1996/E2E_ETL_with_AWS_IAC:pull_request` and
  `ref:refs/heads/main` (branch/env subjects extendable via module variables),
  `AdministratorAccess` attached for now — tighten once the resource set
  stabilizes.

IAM roles/policies for services (Lambda execution, Glue service role, Step
Functions execution) are still pending; the user will dictate their contents
to be baked into `modules/iam`.

## 4. Terraform state of play

Root files: `providers.tf` (AWS ~> 5.0, lock pinned 5.100.0; default tags
Project/Environment/ManagedBy/Repository; `local.account_id` prefers the
pipeline-supplied value, falls back to `data.aws_caller_identity`), `backend.tf`
(partial S3 backend), `variables.tf` (`aws_region`, `env` validated against
dev/qa/prod, `account_id`, `project_name` = attendance-system,
`github_repository`, `github_actions_role_name`,
`data_bucket_name` = ap-south-1-dev-attendance-system-001), `outputs.tf`
(account_id, aws_region, deploy-role ARN, OIDC provider ARN, data bucket
name/ARN, glue artifact path), and `main.tf` wiring `module "iam"` and
`module "s3"`.

Modules done:

- `modules/iam` — GitHub OIDC provider + CI deploy role (details in §3).
  Ingestion Lambda execution role
  `ap-south-1-dev-data-ingestion-lambda-001-role-01` (trust:
  lambda.amazonaws.com) with two inline policies derived from the user's
  supplied JSON: `...-001-cloudwatch-policy` (CreateLogGroup account-wide,
  CreateLogStream/PutLogEvents scoped to
  `/aws/lambda/ap-south-1-dev-data-ingestion-lambda-001:*`) and
  `...-001-s3-policy` (GetObject/PutObject/ListBucket on the workload bucket
  + `/*`). Both are customer-managed policies (`aws_iam_policy` +
  `aws_iam_role_policy_attachment`), NOT inline role policies — user
  explicitly corrected this. Keep that pattern for all future service
  policies. Service roles for Glue and Step Functions will be added here too.
- `modules/s3` — workload bucket management: ownership controls
  (BucketOwnerEnforced), versioning (toggle), SSE AES-256 + bucket key,
  public-access block, deny-non-TLS policy. Outputs include
  `glue_artifact_s3_path = s3://ap-south-1-dev-attendance-system-001/artifacts/glue/attendance.zip`,
  `raw_data_prefix = attendance/raw/`, `output_data_prefix = attendance/processed/`.
- `modules/lambda` — ingestion Lambda
  `ap-south-1-dev-data-ingestion-lambda-001` (python3.12,
  `app.lambda_handler`, timeout 120s, memory 128MB) packaged at plan time by
  Terraform's `archive_file` from `src/code/lambda/ingestion` into
  `src/infra/build/<function>.zip` (gitignored); `source_code_hash` drives
  redeploy on source change. Provider `hashicorp/archive` v2.8.1 added to the
  lock file. Role/policy names carry the `<region>-<env>-` prefix (IAM names
  are account-unique; qa/prod will define their own instances) even though
  the user's input listed bare service names — user was told and did not
  object; the log-group ARN in their own policy assumes the prefixed function
  name.
- `modules/glue` — attendance Glue job
  `ap-south-1-dev-attendance-calculation-glue-etl-001` (Glue 4.0, glueetl
  command, python 3, 2x G.1X autoscaling workers, timeout 60 min, 1 retry).
  Packaging mirrors the Lambda pattern plus the Glue constraint that
  ScriptLocation must be a .py file: `archive_file` zips
  `src/code/glue/scripts` into `src/infra/build/<job>.zip` and TF uploads it
  to `artefacts/glue/attendance-calculation-glue-etl-001.zip` in the workload
  bucket (note British "artefacts" per user's spec) as `--extra-py-files`
  (zipimport serves `transformations/` and `utils/`), while `app.py` is
  uploaded separately to
  `artefacts/glue/attendance-calculation-glue-etl-001/app.py` and referenced
  by ScriptLocation. Job argument `--bucket-name` carries the workload bucket
  to `getResolvedOptions` in app.py. Glue role
  `ap-south-1-dev-attendance-calculation-glue-etl-001-role-01`
  (glue.amazonaws.com trust) carries managed policy
  `...-001-s3-policy` (user-supplied doc; bucket ARN added alongside `/*` so
  ListBucket is effective) plus AWS-managed `AWSGlueServiceRole` and
  `AWSGlueConsoleFullAccess`.

- `modules/glue-catalog` — Glue catalog exposure of the processed output.
  Catalog identity `ap-south-1-dev-attendance` (user's "attedance" confirmed
  as typo) is carried as description/tag on the database and table, since AWS
  Glue has one implicit catalog per account-region with no nameable catalog
  resource. Database `attendance-system-<env>` (env suffix appended after the
  user's correction that the implicit catalog is not a distinct addressable
  entity) and table `attendance-status` (still stable across envs since the
  database is now env-scoped). Table is EXTERNAL_TABLE over Parquet at
  `s3://ap-south-1-dev-attendance-system-001/attendance/output/`, hive-
  partitioned by org_id (string) and shift_date (date) matching the job's
  `.partitionBy("org_id","shift_date")`; the 15 storage columns mirror the
  job's final dataframe (temporal types for timestamps; HH:MM strings for
  duration columns; org_id/shift_date live in PartitionKeys per Hive
  convention). CAVEAT resolved by the -<env> suffix: qa/prod databases no
  longer collide.

- `modules/step-functions` — orchestration state machine
  `ap-south-1-dev-etl-orchestration-001` (STANDARD type so executions have
  full history; EventBridge schedules target it next). The module templates
  `orchestration.json` (which lives inside the module dir) via `templatefile`
  injecting ingestion Lambda ARN, Glue job name, workload bucket, and the
  bare raw prefix `attendance/raw/` — the ingestion Lambda appends
  `dt=<today UTC>/` itself, producing attendance/raw/dt=YYYY-MM-DD/<file>
  keys (user-confirmed input convention). Eight parallel ingestion branches
  then one Glue step using the `.sync` integration, so the state machine
  goes green only after the Glue run succeeds and red if it fails — never on
  mere invocation. Execution role
  `ap-south-1-dev-etl-orchestration-001-role` (states.amazonaws.com trust)
  carries AWS-managed `AWSLambdaRole` (lambda:InvokeFunction) and managed
  policy `ap-south-1-dev-etl-orchestration-001-glue-policy`: user's
  StartJobRun-on-* statement verbatim plus a second statement granting
  glue:GetJobRun/GetJobRuns/BatchStopJobRun scoped to the Glue job ARN,
  which the .sync pattern requires for polling and cancellation.

Modules still to build (agreed order): eventbridge (schedule targeting the
state machine) → GitHub Actions workflows → README.md polish.

Dev state file: `infra/terraform/dev/terraform.tfstate` in the state bucket.
qa/prod states do not exist yet.

## 5. Known follow-ups / decisions pending

1. **Glue artifact**: CI will zip `src/code/glue/scripts` and upload to
   `artifacts/glue/attendance.zip` in the workload bucket (versioned by CI
   run); the Glue job's `script_location` will point there. No dependency on
   the old zip, which is unavailable anyway.
2. **Output path alignment**: module declares `attendance/processed/` but
   the Glue app still writes `attendance/raw/output/`. When building the glue
   + catalog modules, standardize on `attendance/processed/` in app code and
   point the catalog table there.
3. **Input partition alignment**: RESOLVED — import_files.py derives
   dt=<today UTC> matching the ingestion Lambda's output keys.
4. **Lambda ingestion source**: app fetches from
   `raw.githubusercontent.com/krohit-bkk/attendance_system/main/data_generator/output/...`
   — external repo acting as the sample data source. Leave as-is unless the
   user says otherwise.
5. **State machine parameters**: `orchestration.json` hard-codes Lambda ARN,
   bucket `kumar-project-attendance-bucket`, and Glue job name `attendance`;
   the step-functions module must inject region/env/account/bucket/job-name
   via `templatefile()` variables.
6. **GitHub Actions**: workflows not yet written. Planned shape: PR-triggered
   fmt/validate/plan; merge-to-main deploy via
   `aws-actions/configure-aws-credentials@v4` assuming the deploy role above,
   with bucket/state key/region/env from repository variables. Glue artifact
   zip-and-upload happens in the same workflow.
7. **README.md** at repo root is still a placeholder; finalize near the end.

## 6. How to work here (operational notes)

- Always work on `feature/setup_iac`; conventional commits; push after each
  verified step. Never commit `.DS_Store` or tfstate.
- Local one-time commands already proven (from repo root):
  ```
  terraform -chdir=src/infra init -input=false \
    -backend-config="bucket=ap-south-1-attendance-system-tf-001" \
    -backend-config="key=infra/terraform/dev/terraform.tfstate" \
    -backend-config="region=ap-south-1"
  terraform -chdir=src/infra fmt -recursive
  terraform -chdir=src/infra validate
  terraform -chdir=src/infra plan -input=false -var="env=dev" -var="aws_region=ap-south-1"
  ```
- The user's local AWS credentials sometimes go stale; verify with
  `aws sts get-caller-identity` before anything AWS-touching, and expect
  account `766839612515` / user `iam_kumar`.
- After any infra change: fmt → validate → plan (review: expects only the
  intended resources) → apply → commit → push. Show plan summaries before
  applying anything with a destroy in it.
- The user drives pacing: one service/step at a time, explicit confirmation
  before moving on. Do not batch ahead of their confirmation.

## 7. Work log

- `2f552b5` — branch `feature/setup_iac` created from main; committed specs,
  `src/code` (lambda + glue), `src/infra` skeleton, `.gitignore`.
- `bab9642` — TF root config (providers/backend/variables/outputs/main) and
  `modules/iam` with GitHub OIDC + deploy role; lock file committed.
- Buckets `ap-south-1-attendance-system-tf-001` (hardened) and
  `ap-south-1-dev-attendance-system-001` created via CLI.
- Bootstrap apply: OIDC provider + deploy role created; dev state file first
  written to the state bucket.
- `81ea66e` — backend comment updated to the env-agnostic state bucket name.
- `ec79aab` — `modules/s3` added; workload bucket imported into state and
  its settings (ownership, versioning, SSE, PAB, TLS-deny policy) applied:
  5 added, 1 changed, 0 destroyed.
- This KIRO.md created at the end of the bootstrap + S3 steps.
- Lambda step: added `modules/lambda` plus ingestion Lambda role/policies in
  `modules/iam`; applied cleanly (4 added, 0 destroyed) creating role, both
  policies, and function
  `arn:aws:lambda:ap-south-1:766839612515:function:ap-south-1-dev-data-ingestion-lambda-001`;
  deployed config verified via `aws lambda get-function-configuration`
  (python3.12, handler app.lambda_handler, timeout 120, role attached, code
  size 1498 bytes).
- Policy fix: converted both ingestion Lambda policies from inline
  `aws_iam_role_policy` to managed `aws_iam_policy` + attachment (4 added,
  2 destroyed); verified via `list-attached-role-policies` (both managed
  policies attached) and `list-role-policies` (empty).
- Glue step: added `modules/glue` plus Glue role/policies in `modules/iam`;
  applied cleanly (8 added, 0 destroyed). Verified on AWS: job config
  (role attached, ScriptLocation points at the uploaded app.py,
  `--extra-py-files` at the artefacts zip, `--bucket-name` set, 2x G.1X,
  Glue 4.0) and role carries exactly the three managed policies (own S3,
  AWSGlueServiceRole, AWSGlueConsoleFullAccess) with no inline policies.
  Two build-time catches worth remembering: valid worker_type values are
  e.g. G.1X (not G.1), and Terraform `replace()` is plain-string matching,
  so suffix tricks need `trimsuffix()`.
- Catalog step: added `modules/glue-catalog`; applied cleanly (2 added:
  database attendance-system, table attendance-status). Verified on AWS:
  database description carries catalog identity ap-south-1-dev-attendance;
  table location s3://ap-south-1-dev-attendance-system-001/attendance/output/
  with the 17-column schema and Parquet input format. s3 module's
  output_data_prefix updated from attendance/processed/ to attendance/output/
  to match the user's app.py line-43 edit (also committed). Provider syntax
  catches: block is `ser_de_info` (not serde_info) and aws_glue_catalog_table
  takes no tags argument.
- Catalog follow-ups (user-requested): database renamed to
  attendance-system-dev (forces replacement of db+table: 2 added, 2
  destroyed), and the table now declares partition_keys org_id (string) and
  shift_date (date), removed from storage columns per Hive convention,
  matching the user's app.py `.partitionBy("org_id","shift_date")` edit
  (committed together). Verified via get-table: location, 15 storage
  columns, PartitionKeys org_id/shift_date. Partition discovery after job
  runs will need MSCK REPAIR TABLE or a crawler — noted as pending item.
- Artefact sync gotcha found and fixed: `aws_s3_object` with only `source`
  set does NOT detect source-file edits (source is a static path; etag is
  remote-computed), so two app.py edits silently never reached S3 — the Glue
  console still showed the old attendance/raw/output code. Fix: bind
  `etag = filemd5(...)` on the entry-script object and
  `etag = archive_file.output_md5` on the zip so content changes always show
  as plan diffs. After the fix both objects updated (and the zip again after
  adding `excludes = [".DS_Store"]` — archive provider v2.8 uses an excludes
  list attribute, not exclude blocks — verified the zip now contains only
  app.py, transformations/, utils/). Apply the same etag-binding pattern to
  any future uploaded artefacts.
- Step Functions step: added `modules/step-functions` plus orchestration
  role/policies in `modules/iam`; applied cleanly (5 added, 0 destroyed).
  Verified on AWS: state machine name/type/role, definition JSON confirms
  the `.sync` glue resource with the prefixed job name, all 8 branches invoke
  the prefixed Lambda with the workload bucket and attendance/raw/ prefix,
  and the role carries exactly AWSLambdaRole plus the env-prefixed glue
  policy. Remaining app-code gap: import_files.py still hard-codes
  dt=2026-11-01 instead of reading the latest attendance/raw/dt=<date>/
  partition (or accepting a --input-date job argument).
- Glue runtime fix: first end-to-end state machine run had all 8 ingestion
  Lambdas succeed but the Glue job fail with `ModuleNotFoundError: No module
  named 'utils'`. Cause: utils/ and transformations/ lacked __init__.py, so
  they were namespace packages — fine on a filesystem import, but zipimport
  (how Glue serves --extra-py-files zips) does not support namespace
  packages. Fix: added empty __init__.py to both packages; the etag-bound zip
  object republished automatically (one etag change) and the zip now lists
  the markers. Rule for future artefact zips: every importable package needs
  __init__.py.
- Glue run-args gotcha: even though the Glue job's DefaultArguments carry
  --bucket-name, a run started by the Step Functions glue:startJobRun
  integration shows JobRun.Arguments with only integration-supplied entries
  (observed: --enable-auto-scaling alone), and the script's argv missed
  --bucket-name, producing KeyError: 'bucket-name' in app.py. Fix: the
  state machine's job_attendance step now passes an explicit run Arguments
  map — {"--bucket-name": bucket, "--extra-py-files": artefact zip s3 uri}
  — injected through templatefile from the s3/glue module outputs. Job
  defaults remain as documentation but are not relied on for script-facing
  args. Rule: anything getResolvedOptions parses must be supplied per run by
  the orchestrator.
- Third run's error (ValueError: dest= is required for options like '--')
  was source corruption, not infra: app.py line 16 had become
  `getResolvedOptions(sys.argv, ['JOB_NAMEbucket-name', ''])` — inner quotes
  lost — present identically in the repo file, the S3 entry script, and the
  zip. That also retroactively explains the earlier KeyError 'bucket-name'
  (the parser was never asked for that option). Fix: restored
  ['JOB_NAME', 'bucket-name']; etag-bound objects republished both artefacts
  automatically and S3+zip now show the corrected line. Also closed the
  long-standing input-date gap in import_files.py: it now derives
  attendance/raw/dt=<today UTC>/ to mirror the ingestion Lambda instead of
  hard-coding dt=2026-11-01. Lesson: quote-mangling in a source file ships
  silently through etag-bound artefact publishing — eyeball the exact failing
  source line in CloudWatch traces before blaming orchestrator wiring.
