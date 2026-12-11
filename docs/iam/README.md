# IAM: what the lab forces and what I would do in a real account

Learner Lab does not allow `iam:CreateRole`, so every instance uses the
provided **LabInstanceProfile / LabRole**. That role can do far more than the
platform needs, which breaks least privilege.

Terraform renders the policy I would attach to a dedicated node role instead
(`terraform output -raw least_privilege_policy_json`). It is saved in
[`node-policy.json`](node-policy.json):

| Statement | Allows | Why |
| --- | --- | --- |
| ReadOwnSecrets | `ssm:GetParameter*` on `/ci-arman-sarsenbayev-3708/*` only | Nodes and DB servers read their own passwords at boot |
| DecryptSecretsViaSsmOnly | `kms:Decrypt`, only when called through SSM | SecureString parameters are KMS-encrypted |
| AttachmentsReadWrite | S3 get/put/delete on `bucket/items/*` | App attachments |
| BackupsWriteOnlyFromDb | S3 put/get on `bucket/backups/*` | Hourly mysqldump upload and restore |
| BucketHealthCheck | `s3:ListBucket` on the bucket | `/readyz` storage check |
| PullOwnImage + EcrLogin | Pull from `ci-arman-sarsenbayev-3708-*` repos | Nodes pull the app image |
| MetricsAndLogs | CloudWatch metrics and logs in us-east-1 | Monitoring and central logs |
| OwnDbSnapshots | Create/delete snapshots tagged `Project=ci-arman-sarsenbayev-3708` | Scheduled EBS snapshots |

In a real account I would split this further: one role for the Kubernetes
nodes (no backups, no snapshots) and one for the DB servers (no ECR, no
`items/*`).
