#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# teardown_oidc.sh
#
# Removes the GitHub Actions OIDC provider and deploy role created by
# setup_oidc.sh. Run this only for full environment teardown — running this
# before tf-destroy will break the pipeline's ability to authenticate.
#
# Usage:
#   ./teardown_oidc.sh [OPTIONS]
#
# Options:
#   --account-id   AWS account ID   (default: resolved from caller identity)
#   --role-name    IAM role name    (default: ap-south-1-dev-github-actions-deploy-role)
# -----------------------------------------------------------------------------

set -euo pipefail

ROLE_NAME="ap-south-1-dev-github-actions-deploy-role"
ACCOUNT_ID=""

while [[ $# -gt 0 ]]; do
  case $1 in
    --account-id) ACCOUNT_ID="$2"; shift 2 ;;
    --role-name)  ROLE_NAME="$2";  shift 2 ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
done

if [[ -z "$ACCOUNT_ID" ]]; then
  ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
fi

OIDC_PROVIDER_ARN="arn:aws:iam::${ACCOUNT_ID}:oidc-provider/token.actions.githubusercontent.com"

echo "=========================================="
echo "Teardown: GitHub Actions OIDC"
echo "Account : ${ACCOUNT_ID}"
echo "Role    : ${ROLE_NAME}"
echo "=========================================="
echo ""
read -r -p "This will delete the OIDC provider and deploy role. Continue? [yes/N] " CONFIRM
[[ "${CONFIRM}" == "yes" ]] || { echo "Aborted."; exit 0; }

# ---------- detach policies from role ----------------------------------------
echo ""
echo "[1/3] Detaching role policies..."
POLICIES=$(aws iam list-attached-role-policies \
  --role-name "${ROLE_NAME}" \
  --query 'AttachedPolicies[].PolicyArn' \
  --output text 2>/dev/null || echo "")

for P in $POLICIES; do
  aws iam detach-role-policy --role-name "${ROLE_NAME}" --policy-arn "${P}"
  echo "      detached ${P}"
done

# ---------- delete role -------------------------------------------------------
echo ""
echo "[2/3] Deleting role..."
if aws iam delete-role --role-name "${ROLE_NAME}" 2>/dev/null; then
  echo "      deleted"
else
  echo "      role not found — skipping"
fi

# ---------- delete OIDC provider ---------------------------------------------
echo ""
echo "[3/3] Deleting OIDC provider..."
if aws iam delete-open-id-connect-provider \
     --open-id-connect-provider-arn "${OIDC_PROVIDER_ARN}" 2>/dev/null; then
  echo "      deleted"
else
  echo "      provider not found — skipping"
fi

echo ""
echo "Teardown complete."
