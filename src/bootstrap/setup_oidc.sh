#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# setup_oidc.sh
#
# One-time bootstrap: creates the GitHub Actions OIDC provider and deploy role
# in the target AWS account. Must run BEFORE the Terraform pipeline because the
# pipeline authenticates via this role.
#
# Idempotent: each step checks whether the resource already exists and skips
# creation if it does.
#
# Usage:
#   ./setup_oidc.sh [OPTIONS]
#
# Options:
#   --account-id       AWS account ID          (default: resolved from caller identity)
#   --region           AWS region              (default: ap-south-1)
#   --repo             GitHub owner/repo       (default: gitkumar1996/E2E_ETL_with_AWS_IAC)
#   --owner-id         GitHub owner numeric ID (default: 180855762)
#   --repo-id          GitHub repo numeric ID  (default: 1516820204)
#   --role-name        IAM role name           (default: ap-south-1-dev-github-actions-deploy-role)
#
# Prerequisites:
#   - AWS CLI configured with credentials that can create IAM resources
#   - jq installed (brew install jq)
# -----------------------------------------------------------------------------

set -euo pipefail

# ---------- defaults ---------------------------------------------------------
REGION="ap-south-1"
REPO="gitkumar1996/E2E_ETL_with_AWS_IAC"
OWNER_ID="180855762"
REPO_ID="1516820204"
ROLE_NAME="ap-south-1-dev-github-actions-deploy-role"
ACCOUNT_ID=""

OIDC_URL="https://token.actions.githubusercontent.com"
AUDIENCE="sts.amazonaws.com"
THUMBPRINT="0000000000000000000000000000000000000000"

# ---------- argument parsing -------------------------------------------------
while [[ $# -gt 0 ]]; do
  case $1 in
    --account-id) ACCOUNT_ID="$2"; shift 2 ;;
    --region)     REGION="$2";     shift 2 ;;
    --repo)       REPO="$2";       shift 2 ;;
    --owner-id)   OWNER_ID="$2";   shift 2 ;;
    --repo-id)    REPO_ID="$2";    shift 2 ;;
    --role-name)  ROLE_NAME="$2";  shift 2 ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
done

# ---------- resolve account ID -----------------------------------------------
if [[ -z "$ACCOUNT_ID" ]]; then
  ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
fi

OWNER="${REPO%%/*}"
REPO_NAME="${REPO##*/}"

echo "=========================================="
echo "Bootstrap: GitHub Actions OIDC"
echo "=========================================="
echo "Account  : ${ACCOUNT_ID}"
echo "Region   : ${REGION}"
echo "Repo     : ${REPO}"
echo "Owner ID : ${OWNER_ID}"
echo "Repo ID  : ${REPO_ID}"
echo "Role     : ${ROLE_NAME}"
echo "=========================================="

OIDC_PROVIDER_ARN="arn:aws:iam::${ACCOUNT_ID}:oidc-provider/token.actions.githubusercontent.com"

# ---------- step 1: OIDC provider --------------------------------------------
echo ""
echo "[1/3] OIDC provider..."

if aws iam get-open-id-connect-provider \
     --open-id-connect-provider-arn "${OIDC_PROVIDER_ARN}" \
     --query 'Url' --output text >/dev/null 2>&1; then
  echo "      already exists — skipping"
else
  aws iam create-open-id-connect-provider \
    --url "${OIDC_URL}" \
    --client-id-list "${AUDIENCE}" \
    --thumbprint-list "${THUMBPRINT}" \
    --tags Key=ManagedBy,Value=bootstrap Key=Repository,Value="${REPO}" \
    --query 'OpenIDConnectProviderArn' --output text
  echo "      created"
fi

# ---------- step 2: trust policy document ------------------------------------
echo ""
echo "[2/3] Deploy role..."

TRUST_POLICY=$(cat <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": {
      "Federated": "${OIDC_PROVIDER_ARN}"
    },
    "Action": "sts:AssumeRoleWithWebIdentity",
    "Condition": {
      "StringEquals": {
        "token.actions.githubusercontent.com:aud": "${AUDIENCE}"
      },
      "StringLike": {
        "token.actions.githubusercontent.com:sub": [
          "repo:${REPO}:pull_request",
          "repo:${REPO}:ref:refs/heads/main",
          "repo:${OWNER}@${OWNER_ID}/${REPO_NAME}@${REPO_ID}:pull_request",
          "repo:${OWNER}@${OWNER_ID}/${REPO_NAME}@${REPO_ID}:ref:refs/heads/main"
        ]
      }
    }
  }]
}
EOF
)

if aws iam get-role --role-name "${ROLE_NAME}" \
     --query 'Role.RoleName' --output text >/dev/null 2>&1; then
  echo "      role already exists — updating trust policy"
  aws iam update-assume-role-policy \
    --role-name "${ROLE_NAME}" \
    --policy-document "${TRUST_POLICY}"
  echo "      trust policy updated"
else
  ROLE_ARN=$(aws iam create-role \
    --role-name "${ROLE_NAME}" \
    --assume-role-policy-document "${TRUST_POLICY}" \
    --description "GitHub Actions CI deploy role for ${REPO}" \
    --max-session-duration 3600 \
    --tags Key=ManagedBy,Value=bootstrap Key=Repository,Value="${REPO}" \
    --query 'Role.Arn' --output text)
  echo "      created: ${ROLE_ARN}"
fi

# ---------- step 3: attach AdministratorAccess -------------------------------
echo ""
echo "[3/3] Attaching AdministratorAccess..."

aws iam attach-role-policy \
  --role-name "${ROLE_NAME}" \
  --policy-arn "arn:aws:iam::aws:policy/AdministratorAccess" 2>/dev/null || true
echo "      done (no-op if already attached)"

# ---------- summary ----------------------------------------------------------
ROLE_ARN=$(aws iam get-role --role-name "${ROLE_NAME}" \
  --query 'Role.Arn' --output text)

echo ""
echo "=========================================="
echo "Bootstrap complete."
echo ""
echo "GitHub secret to set:"
echo "  Name : AWS_ROLE_ARN"
echo "  Value: ${ROLE_ARN}"
echo "=========================================="
