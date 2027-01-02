# Bootstrap

One-time setup scripts for GitHub Actions OIDC federation.

These scripts live outside Terraform because the pipeline needs the OIDC
provider and deploy role to exist before it can authenticate. Managing them
inside TF would create a chicken-and-egg problem.

## Scripts

### setup_oidc.sh

Creates the OIDC provider and deploy role. Idempotent — safe to re-run.

```bash
cd src/bootstrap
./setup_oidc.sh
```

With explicit values (defaults are set for this project):

```bash
./setup_oidc.sh \
  --account-id 766839612515 \
  --region     ap-south-1 \
  --repo       gitkumar1996/E2E_ETL_with_AWS_IAC \
  --owner-id   180855762 \
  --repo-id    1516820204 \
  --role-name  ap-south-1-dev-github-actions-deploy-role
```

The script prints the role ARN at the end. Set it as the `AWS_ROLE_ARN`
GitHub repository secret.

### teardown_oidc.sh

Deletes the OIDC provider and deploy role. Prompts for confirmation.
Run this AFTER `terraform destroy`, never before — destroying the role
before TF destroy means the pipeline can't authenticate to run destroy.

```bash
cd src/bootstrap
./teardown_oidc.sh
```

## How the numeric IDs were discovered

GitHub appends numeric IDs to the `sub` claim in OIDC tokens:

```
repo:gitkumar1996@180855762/E2E_ETL_with_AWS_IAC@1516820204:pull_request
```

These values came from decoding the actual JWT during a workflow run.
If you fork this repo or transfer it to a different account, rerun
setup_oidc.sh with the correct --owner-id and --repo-id values.

The IDs can be found from:
- owner_id:  https://api.github.com/users/<username>  → .id
- repo_id:   https://api.github.com/repos/<owner>/<repo> → .id
