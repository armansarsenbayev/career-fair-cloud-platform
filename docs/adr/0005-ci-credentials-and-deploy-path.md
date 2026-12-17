# ADR 0005: CI credentials and the deploy path on Learner Lab

**Status:** accepted

## Context
GitHub Actions must push the image to ECR and deploy it to the k3s cluster.
The right way is GitHub OIDC: the workflow gets a short-lived token and
assumes an IAM role that trusts only this repository. Learner Lab does not
allow creating IAM roles or OIDC providers. The k3s API (6443) is private and
must stay private.

## Decision
- **Credentials:** the Learner Lab session keys (access key, secret key,
  session token) are stored as encrypted repository secrets by
  `scripts/gh-lab-secrets.sh` after each `Start Lab`. They expire with the
  session (about 4 hours). A repository variable `DEPLOY_ENABLED` turns the
  push and deploy jobs on only while the lab runs, so CI stays green (lint,
  tests, scans, build) when the lab is off.
- **Deploy path:** no SSH and no Kubernetes API from the internet. The job
  uploads the manifests to S3 and calls **SSM Run Command** on the k3s server,
  which runs `deploy-app.sh <tag>`: Secret from SSM Parameter Store,
  `kubectl apply`, `kubectl rollout status`. A failed rollout fails the job,
  and the job then runs `kubectl rollout undo`.
- **Tags:** the image tag is the 12-character git SHA; the ECR repository has
  immutable tags, so a tag always means the same code.

## Alternatives considered
| Option | Why not |
| --- | --- |
| GitHub OIDC + IAM role | Best practice, impossible in Learner Lab (no IAM role creation). The trust policy I would use is in the report |
| Self-hosted runner on the k3s server | Runner registration token is manual every session, and the runner would run untrusted PR code next to the control plane |
| Open 6443 to GitHub's IP ranges | Exposes the Kubernetes API to the internet |
| Long-lived IAM user keys | Not allowed in the lab, and the worst option anyway |

## Consequences
- After every `Start Lab` I run one script to refresh the secrets.
- Deploys only happen while the lab is running; that matches the budget rule
  (resources live only while I work).
- In a real account the only change is replacing the three secrets with
  `role-to-assume` in `aws-actions/configure-aws-credentials`.
