# Attendance Status ETL — End-to-End AWS Pipeline with IaC and CI/CD

An end-to-end data engineering project that solves a real-world HR analytics
problem: calculating employee attendance status from raw punch data. The
solution is built entirely on AWS, provisioned with Terraform, and deployed
automatically via GitHub Actions.

---

## Problem Statement

Given a set of employee master data, shift assignments, organization-level
settings, holiday calendars, leave records, and raw punch/swipe data, determine
the **final attendance status** for every employee for every applicable date.

The objective is not simply to count punches — it is to combine multiple
dimensions of information and apply business rules to arrive at a single,
authoritative status per employee per day.

### Input entities

| Entity | Key fields |
|---|---|
| Employee | Org_ID, Employee_ID, Date_Of_Joining, Date_Of_Birth, Date_Of_Anniversary |
| Organization | Org_ID, Org_Name |
| Organization_Level_Settings | Buffer_In_Time, Buffer_Out_Time, Grace_Period, Single_Punch_Enabled, Birthday/Anniversary flags |
| Shift | Shift_ID, Shift_Type (Regular / Morning / Afternoon / Night / Week-Off), Shift_Start/End Time |
| Holiday_Calendar | Holiday_Date, Holiday_Type |
| Leave | Leave_Start/End_Date, Leave_Type (Full Day / Half Day) |
| Default_Rules | Special_Executive_IDs (always marked Present regardless of punch) |
| Employee_Punch | Punch_Date, Punch_Time, Medium (WebApp / MobileApp / POS) |

> `Employee_ID` is unique only within an organization. The business key is `(Org_ID, Employee_ID)`.

### Attendance status calculation (staged logic)

The engine applies rules in a defined precedence order:

1. Identify the employee's shift for the date (explode shift date ranges).
2. Apply buffer and grace period to determine effective shift window.
3. Filter punches that fall within the effective shift window.
4. Derive Punch-In (first punch) and Punch-Out (last punch); handle single-punch orgs.
5. Calculate time spent; compare against full-day and half-day thresholds.
6. Base status: **Present / Half Day / Absent / Week-Off**.
7. Override with **Special Executive** rule (always Present if in default_rules).
8. Override with **Holiday** (takes precedence over base status).
9. Enrich with **Birthday** and/or **Anniversary** label if org has those flags enabled.
10. Apply **Leave** (Full Day Leave overrides everything; Half Day Leave adjusts based on time spent).

### Output schema

| Column | Description |
|---|---|
| Org_ID | Organization |
| Employee_ID | Employee |
| Shift_Date | Attendance date |
| Shift_Type | Shift type for the date |
| Punch_In_Time | First valid punch |
| Punch_Out_Time | Last valid punch |
| Effective_Time_Spent | HH:MM time worked |
| Attendance_Status | Final calculated status |

Full spec: [`Attendance_System.md`](./Attendance_System.md) | Entity reference: [`System_Entities.md`](./System_Entities.md)

---

## Architecture

![AWS Architecture](./artefacts/Architecture.png)

> Architecture source file: [`artefacts/Architecture.drawio`](./artefacts/Architecture.drawio)

### Pipeline flow

```
GitHub (raw CSV data)
        │
        ▼
┌─────────────────────────────────────────────────────┐
│  EventBridge Schedule (daily cron)                  │
│          │                                          │
│          ▼                                          │
│  Step Functions State Machine                       │
│  ┌─────────────────────────────────────────────┐   │
│  │  Parallel ingestion (8 branches)            │   │
│  │  Lambda × 8  ──►  S3: attendance/raw/dt=*/  │   │
│  └─────────────────────────────────────────────┘   │
│          │                                          │
│          ▼                                          │
│  AWS Glue ETL Job (.sync — waits for completion)    │
│    reads  : s3://.../attendance/raw/dt=<today>/     │
│    writes : s3://.../attendance/output/             │
│             (partitioned by org_id, shift_date)     │
│          │                                          │
│          ▼                                          │
│  Glue Catalog Table  ──►  queryable via Athena      │
└─────────────────────────────────────────────────────┘
```

### AWS services used

| Service | Role |
|---|---|
| **Lambda** | Pulls each input CSV from GitHub and lands it in S3 under a dated partition |
| **S3** | Raw input zone (`attendance/raw/dt=YYYY-MM-DD/`), Glue artefacts, processed output |
| **AWS Glue** | PySpark ETL job that runs the attendance calculation logic |
| **Glue Data Catalog** | Exposes the processed output as a queryable table |
| **Step Functions** | Orchestrates ingestion → ETL with a `.sync` Glue integration (waits for outcome before succeeding/failing) |
| **EventBridge Scheduler** | Triggers the state machine on a daily schedule |
| **IAM** | Least-privilege execution roles for each service |

---

## Infrastructure as Code

All AWS resources are provisioned with **Terraform**, following a strict
multi-module layout where `src/infra/main.tf` contains only module calls.

```
src/infra/
├── main.tf               # module wiring only
├── variables.tf          # all root inputs
├── outputs.tf            # all root outputs
├── providers.tf          # AWS provider + default tags
├── backend.tf            # partial S3 backend (env-keyed state)
└── modules/
    ├── iam/              # service execution roles + policies
    ├── s3/               # workload data bucket
    ├── lambda/           # ingestion Lambda + archive_file packaging
    ├── glue/             # Glue job + artefact upload
    ├── glue-catalog/     # Glue database + attendance-status table
    └── step-functions/   # state machine (templatefile-rendered definition)
```

### State management

TF state lives in a dedicated, hardened S3 bucket (`ap-south-1-attendance-system-tf-001`)
that is intentionally **not** managed by Terraform itself. Environment-scoped
state keys keep dev/qa/prod isolated:

```
s3://ap-south-1-attendance-system-tf-001/infra/terraform/<env>/terraform.tfstate
```

### Bootstrap (one-time, before first pipeline run)

The GitHub Actions OIDC provider and deploy role are created via a shell script
rather than Terraform, to avoid a chicken-and-egg dependency:

```bash
cd src/bootstrap
bash setup_oidc.sh
```

The script is idempotent and prints the role ARN to set as a GitHub secret.
See [`src/bootstrap/README.md`](./src/bootstrap/README.md) for full details.

---

## CI/CD

GitHub Actions workflows live in `.github/workflows/`.

| Workflow | Trigger | What it does |
|---|---|---|
| `tf-plan` | PR → `main` | fmt-check → init → validate → plan. Posts plan output to the PR summary for review. No apply. |
| `tf-apply` | Push to `main` (post-merge) | fmt-check → init → validate → plan → **apply**, all in one job. Single-runner design is intentional: Terraform builds Lambda/Glue zip artefacts during plan; they must be available on the same runner for apply. |
| `tf-destroy` | Manual (`workflow_dispatch`) | Full destroy. Requires typing `"yes"` in the confirmation input. |

### Authentication

Workflows authenticate to AWS via **OIDC** — no long-lived access keys anywhere.
The runner requests a short-lived token from GitHub, exchanges it with AWS STS
via `AssumeRoleWithWebIdentity`, and assumes the deploy role for the duration
of the job.

Required GitHub repository configuration:

| Name | Type | Value |
|---|---|---|
| `AWS_ROLE_ARN` | Secret | ARN of the OIDC deploy role |
| `AWS_REGION` | Variable | `ap-south-1` |
| `ENV` | Variable | `dev` |
| `TF_STATE_BUCKET` | Variable | `ap-south-1-attendance-system-tf-001` |
| `TF_STATE_KEY` | Variable | `infra/terraform/dev/terraform.tfstate` |
| `DATA_BUCKET_NAME` | Variable | `ap-south-1-dev-attendance-system-001` |

---

## Repository layout

```
.
├── Attendance_System.md          # Full problem statement and business rules
├── System_Entities.md            # Entity descriptions and field reference
├── artefacts/
│   ├── Architecture.png          # AWS architecture diagram
│   └── Architecture.drawio       # Editable diagram source
├── src/
│   ├── bootstrap/                # One-time OIDC setup scripts
│   │   ├── setup_oidc.sh
│   │   ├── teardown_oidc.sh
│   │   └── README.md
│   ├── code/
│   │   ├── lambda/ingestion/     # Ingestion Lambda source
│   │   │   └── app.py
│   │   └── glue/scripts/         # Glue ETL job source
│   │       ├── app.py
│   │       ├── transformations/
│   │       └── utils/
│   └── infra/                    # Terraform root + modules
│       ├── main.tf
│       ├── modules/
│       └── ...
└── .github/workflows/            # CI/CD pipeline definitions
```

---

## Getting started

### Prerequisites

- AWS CLI configured (`aws sts get-caller-identity` should return your account)
- Terraform >= 1.5.0
- A GitHub repository with Actions enabled

### First-time setup

```bash
# 1. Bootstrap OIDC (one-time)
cd src/bootstrap
bash setup_oidc.sh
# Copy the printed role ARN into GitHub → Settings → Secrets → AWS_ROLE_ARN

# 2. Add remaining GitHub repository variables (see CI/CD section above)

# 3. Push a feature branch, raise a PR → tf-plan runs automatically
#    Merge the PR → tf-apply runs automatically and provisions everything
```

### Local Terraform commands

```bash
# From repo root
terraform -chdir=src/infra init -input=false \
  -backend-config="bucket=ap-south-1-attendance-system-tf-001" \
  -backend-config="key=infra/terraform/dev/terraform.tfstate" \
  -backend-config="region=ap-south-1"

terraform -chdir=src/infra plan  -input=false -var="env=dev" -var="aws_region=ap-south-1"
terraform -chdir=src/infra apply -input=false -var="env=dev" -var="aws_region=ap-south-1"
```
