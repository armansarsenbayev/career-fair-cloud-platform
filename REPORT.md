# CSS4005 Final Project Report: Career Fair Booths Cloud Platform

## 0. Cover

| | |
| --- | --- |
| Student | Sarsenbayev Arman, student ID s23069008 |
| Course / stream | CSS4005 |
| Track | AWS, AWS Academy Learner Lab |
| Region / zones | `us-east-1`, zones `us-east-1a` and `us-east-1b` |
| Repository | <https://github.com/armansarsenbayev/career-fair-cloud-platform> (public) |
| Demo video (platform torn down) | <https://drive.google.com/drive/folders/1WDLjBsf7VCRPQi7nlxYhw-BM5gBqwZHL> |
| Submission date | 17 December 2026 |

The demo folder has four recordings: `01-demo-platform-walkthrough` (the live platform through the ALB, the cluster, CI/CD and rollback, CloudWatch and Grafana), `02-drill-db-isolation-and-zone-failure`, `03-drill-db-failover-rto-90s` and `04-cicd-green-pipeline-run9`.

Every screenshot in this report has the prefix `ci-arman-sarsenbayev-3708` or the CIDR `10.86.x.x` visible. Links point to the exact files in the repository. My e-mail address is blacked out on the alert e-mails and the budget form.

## 1. Variant applied

All variant values live in one file, [`infra/terraform.tfvars`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/infra/terraform.tfvars), with no secrets in it.

| Field | My value | Where it is applied (file / screenshot) |
| --- | --- | --- |
| theme | Career fair booths | `APP_NAME` in [`deploy/k8s/10-configmap.yaml`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/deploy/k8s/10-configmap.yaml); items are companies with a hall and booth (Kaspi.kz, Halyk Bank, EPAM Kazakhstan, Kolesa Group), @fig:https, @fig:presigned |
| resource_prefix | `ci-arman-sarsenbayev-3708` | every resource name and the `Project` default tag in [`infra/providers.tf`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/infra/providers.tf); all screenshots |
| vpc_cidr | `10.86.0.0/16` | [`modules/network`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/infra/modules/network/main.tf): six /24 subnets carved with `cidrsubnet`, @fig:subnets |
| traffic_pattern | steady | HPA with a modest 60 % target, ASG target tracking at 60 % node CPU, k6 constant arrival rate scenario [`loadtest/steady.js`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/loadtest/steady.js), @fig:k6 |
| rpo | 1 h | hourly `mysqldump` to S3 and hourly EBS snapshots (systemd timers), async replication lag of seconds, @fig:timers |
| rto | 1 h | restore test 1.19 s (@fig:restore), DB failover 90 s (@fig:failover) |
| monthly_budget_usd | 15 | AWS Budgets monthly cost budget of $15.00 with alerts at 85 % and 100 % actual and 100 % forecast (@fig:budget); single NAT, t3.micro DB, k3s instead of EKS |
| db_engine | mysql | MySQL 8 primary in `db-a` and replica in `db-b`, [`modules/database`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/infra/modules/database/user-data.sh.tftpl), @fig:repl |
| clickhouse_required | no | no ClickHouse node; `CLICKHOUSE_URL` is not set |
| cluster | managed-k8s-if-credits | Learner Lab fallback to `k3s-on-autoscaled-vms`, explained in [ADR 0002](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/docs/adr/0002-k3s-instead-of-eks.md); @fig:nodes |
| hpa_cpu_target | 60 | `averageUtilization: 60` in [`deploy/k8s/50-hpa.yaml`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/deploy/k8s/50-hpa.yaml), @fig:hpaup |
| password_min_length | 14 | `validate_password.length = 14` (@fig:pwvars), app `PASSWORD_MIN_LENGTH=14` (@fig:pwapp), `random_password` length, CI test [`tests/test_password_policy.py`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/tests/test_password_policy.py) |
| password_require_symbol | no | `validate_password.special_char_count = 0`, `PASSWORD_REQUIRE_SYMBOL=no`, generator `special = false`; same CI test |
| alert_cpu_pct | 70 | alarm `ci-arman-sarsenbayev-3708-node-cpu-above-70` (@fig:alarmsok); ASG target 60 % (10 points below the alarm) |
| alert_5xx_per_min | 5 | alarm `ci-arman-sarsenbayev-3708-5xx-above-5-per-min`, fired during the failover drill (@fig:failoveremail) |
| backup_retention_days | 7 | S3 lifecycle `backups/` expire after 7 days (@fig:lifecycle), snapshot script deletes snapshots older than 7 days, binlog expiry 7 days, log retention 7 days |

## 2. Architecture

### 2.1 Diagram

![#fig:arch Architecture of the platform: one VPC `10.86.0.0/16` over two zones with three tiers, the ALB and NAT in the public tier, the k3s cluster in the app tier, MySQL primary and replica in the db tier, plus S3, ECR, SSM Parameter Store, CloudWatch and GitHub Actions. Source: `docs/report/arch.mmd`](docs/report/img/architecture.png)

The request path is: user → ALB (HTTPS 443, public subnets in both zones) → NodePort 30080 on every node → Traefik ingress → Service → app pods → MySQL primary on 3306. Nodes reach S3 through a free gateway endpoint and everything else (ECR, SSM, CloudWatch, OS updates) through one NAT gateway. Nobody has SSH: all admin access goes through SSM Session Manager.

| Component | Resource | Size / count |
| --- | --- | --- |
| Load balancer | ALB in `public-a` + `public-b` | HTTPS 443, HTTP 80 → 301 |
| Kubernetes server | EC2 `10.86.10.10` in `app-a` | t3.small, 20 GB gp3 encrypted |
| Kubernetes agents | ASG over `app-a` + `app-b` | t3.small, min 2, max 4 |
| MySQL primary / replica | EC2 `10.86.20.10` (`db-a`), `10.86.21.10` (`db-b`) | t3.micro, 8 GB root + 10 GB data disk |
| Object storage | S3 `ci-arman-sarsenbayev-3708-files` | `items/` attachments, `backups/` dumps |
| Registry | ECR `ci-arman-sarsenbayev-3708-campus-app` | immutable tags, scan on push |
| Secrets | SSM Parameter Store SecureString | 6 parameters under `/ci-arman-sarsenbayev-3708/` |
| Monitoring | CloudWatch + Prometheus/Grafana in the cluster | 5 alarms, 1 dashboard, 3 log groups |

### 2.2 Shared responsibility

AWS is responsible for the physical data centres, the hypervisor, the network between zones, and the managed services I use as building blocks: ALB, NAT gateway, S3, EBS, ECR, SSM, CloudWatch and KMS. If S3 loses a disk or an availability zone loses power for the ALB, that is AWS's problem to fix.

Everything above the hypervisor is mine: the guest OS on five VMs (patching, users, open ports), k3s itself (version, upgrades, the single control plane node), the Kubernetes objects, the security groups and NACL, IAM policies (on Learner Lab, the documented ideal policy), the secrets and their rotation, the app image and its vulnerabilities, backups and their tests, alarms, and the bill.

Self-hosting MySQL moves a big block of work from AWS to me. With RDS, AWS would install and patch MySQL, take automated backups and snapshots, run Multi-AZ failover and expose metrics. In my design I had to do all of that myself: the install and `validate_password` in user data, GTID replication over TLS, `mysqldump` and EBS snapshot timers with 7 day retention, a restore test, a failover script, and custom CloudWatch metrics for replication lag and connections. Section 7 compares the two options.

### 2.3 Architecture Decision Records

Six ADRs are in [`docs/adr/`](https://github.com/armansarsenbayev/career-fair-cloud-platform/tree/main/docs/adr). Each one has Context, Decision, Alternatives considered and Consequences. Short summary:

| ADR | Decision | Main alternative rejected | Consequence I accept |
| --- | --- | --- | --- |
| [0001](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/docs/adr/0001-single-nat-gateway.md) One NAT gateway | one NAT in `public-a` for both zones + free S3 gateway endpoint | two NATs (about $66 a month, four times my budget) | zone a is a single point of failure for outbound traffic only; inbound keeps working |
| [0002](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/docs/adr/0002-k3s-instead-of-eks.md) k3s instead of EKS | k3s server + agents in an ASG over 2 zones, token from SSM | EKS ($73 a month for the control plane alone) | I run and patch the control plane myself; one server node |
| [0003](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/docs/adr/0003-mysql-gtid-async-replication.md) MySQL async GTID | primary + `super_read_only` replica, GTID, TLS, scripted failover | semi-sync, Group Replication, Orchestrator | RPO equals replication lag (seconds); old primary must be rebuilt after failover |
| [0004](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/docs/adr/0004-ingress-path-and-tls.md) Ingress path and TLS | ALB → NodePort 30080 → Traefik, health check `/readyz`, self-signed cert in ACM | AWS Load Balancer Controller (needs an IAM role), ACM public cert (needs a domain) | browser warning; a real domain would fix it with one resource change |
| [0005](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/docs/adr/0005-ci-credentials-and-deploy-path.md) CI credentials and deploy path | lab session keys in GitHub Secrets, deploy through SSM Run Command | GitHub OIDC (not allowed in the lab), public k3s API | keys must be refreshed every lab session; `DEPLOY_ENABLED` switch |
| [0006](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/docs/adr/0006-monitoring-split.md) Monitoring split | CloudWatch for alarms, logs and infra metrics; Prometheus + Grafana in the cluster for RED and pod metrics | everything in CloudWatch (custom metrics cost money), Loki | two places to look, but each tool does what it is good at |

## 3. Networking

Code: [`infra/modules/network/main.tf`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/infra/modules/network/main.tf) and [`infra/modules/security/main.tf`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/infra/modules/security/main.tf).

**Subnet plan**

| Tier | Zone | CIDR | Route table | Default route |
| --- | --- | --- | --- | --- |
| public | us-east-1a | 10.86.0.0/24 | `rt-public` | `0.0.0.0/0` → internet gateway |
| public | us-east-1b | 10.86.1.0/24 | `rt-public` | `0.0.0.0/0` → internet gateway |
| app | us-east-1a | 10.86.10.0/24 | `rt-app` | `0.0.0.0/0` → NAT gateway (public-a), S3 → gateway endpoint |
| app | us-east-1b | 10.86.11.0/24 | `rt-app` | same |
| db | us-east-1a | 10.86.20.0/24 | `rt-db` | `0.0.0.0/0` → NAT gateway, S3 → gateway endpoint |
| db | us-east-1b | 10.86.21.0/24 | `rt-db` | same |

![#fig:vpcmap VPC resource map: 6 subnets, 4 route tables, NAT and S3 endpoint](docs/report/img/net-vpc-resource-map.png)

![#fig:subnets Subnets with their zones and CIDRs from the AWS CLI](docs/report/img/net-subnets.png)

![#fig:routes Route tables: public to the IGW, private to the NAT gateway and the S3 VPC endpoint](docs/report/img/net-route-tables.png)

**Security groups.** Chaining is done by security group reference, never by the VPC CIDR. The default security group of the VPC is emptied by Terraform.

| SG | Rule | Source / destination | Port | Why |
| --- | --- | --- | --- | --- |
| alb | inbound | `0.0.0.0/0` | 80, 443 | public website; 80 only redirects to 443 |
| alb | outbound | SG `nodes` | 30080 | ALB can only talk to the Traefik NodePort |
| nodes | inbound | SG `alb` | 30080 | ingress from the ALB only |
| nodes | inbound | SG `nodes` (self) | all | k3s API 6443, kubelet 10250, flannel VXLAN 8472/udp, metrics |
| nodes | outbound | `0.0.0.0/0` | all | through NAT: ECR, SSM, CloudWatch, OS updates |
| db | inbound | SG `nodes` | 3306 | app tier only |
| db | inbound | SG `db` (self) | 3306 | replication between primary and replica |
| db | outbound | `0.0.0.0/0` | all | through NAT: OS updates, SSM, S3 backups, CloudWatch |

There is no `0.0.0.0/0` inbound rule anywhere except the ALB on 80 and 443, and no port 22 at all.

![#fig:sgrules All security group rules with the `Project` tag](docs/report/img/net-sg-rules.png)

**Second layer: NACL on the db subnets.** The stateless NACL allows 3306 inbound only from the four app and db subnet CIDRs (rules 100 to 130), then **rule 190 denies 3306 from `0.0.0.0/0`**, and only after that rule 200 allows the ephemeral reply ports 1024 to 65535 that the DB servers need for their own outbound connections. Outbound it allows 443 and 80 (updates, SSM, S3), 3306 to the db subnets (replication) and ephemeral replies. So even if somebody made a mistake in the `db` security group, MySQL would still be closed to everything outside the app and db tiers.

![#fig:nacl db NACL entries: 3306 allowed from app and db subnets, explicit deny 190 before the ephemeral rule](docs/report/img/net-db-nacl.png)

**Evidence: the DB port is unreachable from the internet and from the public tier.** Reachability Analyzer is denied in Learner Lab (`tiros:CreateQuery` is not authorized), so I did an active test. First from my laptop (the internet): `nc` to 10.86.20.10:3306 times out (@fig:nc). Then I launched a temporary t3.micro in `public-a` with a public IP and no SSH, ran `nc` through SSM on it and on the k3s server, and deleted it right after. From the public tier (10.86.0.254) the connection timed out; from the app tier (10.86.10.10) it succeeded (@fig:publictier). The temporary VM and its SG were terminated and deleted in the same step.

![#fig:nc From the internet: 3306 on the primary times out](docs/report/img/net-3306-from-internet-timeout.png)

![#fig:publictier From the public tier the port times out, from the app tier it connects; the test VM is terminated](docs/report/img/net-3306-public-tier-vs-app-tier.png)

## 4. Compute, Linux and the Kubernetes cluster

**Templates and startup scripts.** Every VM comes from a launch template with user data and comes up fully configured with no manual steps:

| Role | Template / startup script |
| --- | --- |
| k3s server | [`modules/cluster/server.sh.tftpl`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/infra/modules/cluster/server.sh.tftpl): reads the join token from SSM into a root-only file, installs k3s v1.33 with `--secrets-encryption`, installs `deploy-app.sh` and the ECR pull secret timer, creates the `campus-secrets` Secret from SSM |
| k3s agents (ASG) | [`modules/cluster/agent.sh.tftpl`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/infra/modules/cluster/agent.sh.tftpl): reads the same token from SSM and joins `https://10.86.10.10:6443` |
| MySQL primary / replica | [`modules/database/user-data.sh.tftpl`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/infra/modules/database/user-data.sh.tftpl): formats and mounts the data disk, installs MySQL, `validate_password`, users and grants, GTID replication over TLS, backup and snapshot timers |

**Hardening.**

- No SSH anywhere: no key pair, no port 22 in any SG, access only with SSM Session Manager (IAM authenticated, logged).
- No passwords or keys in user data: scripts only contain the parameter *names* and read the values with the instance role at boot.
- IMDSv2 only (`http_tokens = required`). The hop limit is 2 on the k3s nodes because the app pods (one network hop further) use the node role for S3; in a real account a dedicated node role keeps that access small (section 8).
- All EBS disks encrypted (root and data), checked by Trivy AWS-0131.
- `unattended-upgrades` installed on every VM for automatic security patches; k3s is pinned to the v1.33 channel and upgraded by changing one variable.
- Services run as non-root where it matters: `mysqld` runs as the `mysql` user, the app container runs as UID 10001 with a read-only root filesystem and all capabilities dropped, Pod Security Admission `restricted` on the namespace.
- Open ports are limited by the SGs above: nodes accept only 30080 from the ALB and node-to-node traffic, DB servers only 3306 from the nodes. I did not save an `ss -tulpn` screenshot before teardown; the SG table and the NACL are the evidence for open ports.

![#fig:userdata Primary DB server: user data finished, backup timers installed](docs/report/img/db-user-data-done.png)

![#fig:systemctl `systemctl status mysql` on the replica in zone b](docs/report/img/db-replica-systemctl.png)

**Cluster.** Variant `managed-k8s-if-credits`, built as the allowed Learner Lab fallback `k3s-on-autoscaled-vms` (ADR 0002): one server in `app-a` and agents in an ASG (min 2, max 4) over `app-a` and `app-b`. Traefik (shipped with k3s) is the ingress controller; the built-in `servicelb` is disabled because the ALB is the load balancer.

![#fig:nodes `kubectl get nodes -L topology.kubernetes.io/zone`: server and one agent in us-east-1a, one agent in us-east-1b](docs/report/img/k8s-nodes-zones.png)

**Workload** ([`deploy/k8s/`](https://github.com/armansarsenbayev/career-fair-cloud-platform/tree/main/deploy/k8s)):

- [`20-deployment.yaml`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/deploy/k8s/20-deployment.yaml): 2 replicas, requests 100m CPU / 128Mi, limits 500m / 256Mi, liveness on `/healthz`, readiness on `/readyz`, `runAsUser: 10001`, `readOnlyRootFilesystem`, `preStop sleep 5`, rolling update with `maxUnavailable: 0`, `maxSurge: 1`.
- Zone spreading: `topologySpreadConstraints` on `topology.kubernetes.io/zone` with `maxSkew: 1`, `DoNotSchedule`, `nodeTaintsPolicy: Honor` and `matchLabelKeys: [pod-template-hash]`, so every new ReplicaSet is spread again after a rollout (I added this after a rollout put both new pods in one zone).
- `30-service.yaml` ClusterIP and `40-ingress.yaml` Traefik Ingress; the ALB target group points at NodePort 30080.
- `10-configmap.yaml` holds all non-secret config (`APP_NAME`, `DB_URL` host, `STORAGE_BACKEND=s3`, password policy values).
- The Secret `campus-secrets` is created at deploy time by `deploy-app.sh` from SSM Parameter Store (never in git), mounted read-only at `/run/secrets/campus` with mode 0440 and read through `DB_PASSWORD_FILE` and `SECRET_KEY_FILE`.
- `50-hpa.yaml`: CPU `averageUtilization: 60`, min 2, max 6. `60-pdb.yaml`: `minAvailable: 1`.

![#fig:pods Pods, Service, Ingress and Secrets in the `career-fair` namespace](docs/report/img/k8s-pods-svc-secrets.png)

![#fig:spread After a rollout the two pods run in different zones (10-86-10-104 in a, 10-86-11-59 in b)](docs/report/img/k8s-pods-spread-zones.png)

**Rolling update and rollback.** During a rolling update to a new image tag I ran a request counter against the ALB every 0.3 s: **72 responses, all 200, zero failed** (@fig:rollout). Then I rolled back with `kubectl rollout undo` and checked `kubectl rollout history` (@fig:history). The CI rollback workflow is shown in section 9.

![#fig:history `rollout history` with the change cause (image tag), `rollout undo` and the new history](docs/report/img/k8s-rollout-history-undo.png)

![#fig:rollout Request counter during the rollout: 72 × 200, no errors](docs/report/img/k8s-rollout-zero-failed.png)

**Node failure drill.** I cordoned and drained the agent `ip-10-86-10-248`: the app pod and Traefik were evicted and rescheduled on the other nodes while the site kept answering, then I uncordoned it (@fig:drain). The zone failure drill (all of zone b) is in section 13.

![#fig:drain Node drain: pods evicted and recreated on the remaining nodes](docs/report/img/k8s-node-drain.png)

## 5. Load balancing and auto scaling

**ALB** ([`modules/alb/main.tf`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/infra/modules/alb/main.tf)): internet-facing in `public-a` and `public-b`. Listener 80 returns `301` to HTTPS, listener 443 uses policy `ELBSecurityPolicy-TLS13-1-2-2021-06` and forwards to target group `ci-arman-sarsenbayev-3708-tg` (port 30080 on the server and on every ASG agent; the ASG registers new agents itself). Health check: `GET /readyz`, matcher 200, every 15 s, healthy after 2, unhealthy after 3. Because the check goes through Traefik and the app, a node is healthy only when a ready pod, MySQL and S3 all answer.

![#fig:redirect HTTP returns 301 to HTTPS; responses come from different pods](docs/report/img/lb-http-301.png)

**Two levels of scaling for a steady pattern.**

- Pods: HPA on CPU with the variant target of 60 %, min 2, max 6.
- Nodes: ASG target tracking on `ASGAverageCPUUtilization` = 60 % (my `alert_cpu_pct` 70 minus 10), min 2, max 4.

For steady traffic a modest target with no scheduled actions is enough: there are no predictable peaks to prepare for, and target tracking reacts to slow changes. Pods react in about 30 s; nodes only if the pods no longer fit.

**Load test.** k6 1.0.0 in Docker, scenario `constant-arrival-rate` (a steady pattern), 40 requests per second for 10 minutes to `/api/items` and `/info` through the ALB, thresholds `p95 < 500 ms` and `failed < 1 %` ([`loadtest/steady.js`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/loadtest/steady.js)). Result: **23,905 requests at 39.9 per second, 0 % failed, p95 360 ms**. The HPA scaled the app **2 → 3 → 4 → 5** replicas during the test and back to **3 → 2** after it. Node CPU stayed under the ASG target, so the node group did not need to grow; node replacement by the ASG is shown in the zone drill.

![#fig:k6 k6 summary: both thresholds passed](docs/report/img/lt-k6-results.png)

![#fig:hpaup `kubectl get hpa -w`: CPU above the 60 % target, replicas growing](docs/report/img/lt-hpa-up.png)

![#fig:hpadown After the test: CPU below target, scale in to 2](docs/report/img/lt-hpa-down.png)

![#fig:grafanaload Grafana during the test: request rate by route, HPA replicas, pod CPU](docs/report/img/lt-grafana-red-under-load.png)

![#fig:grafanapods Grafana: pods created by the HPA during the load test](docs/report/img/lt-grafana-pods-under-load.png)

**Self-healing.** Pod kill: I deleted a running pod; the ReplicaSet created a new one at once and the ALB kept serving from the other pod (@fig:podkill). Node VM termination: during the zone drill the ASG terminated the agent in zone b and launched a replacement in zone a by itself (@fig:asg).

![#fig:podkill Pod kill: a new pod is starting (0/1) while the other one serves](docs/report/img/k8s-pod-kill.png)

**HTTPS.** I have no domain, so Terraform generates a self-signed certificate with the `tls` provider and imports it into ACM. The browser shows a warning (`NET::ERR_CERT_AUTHORITY_INVALID`); after accepting it the site works over HTTPS (@fig:certwarn, @fig:https). With a domain I would request an ACM certificate with DNS validation and add a Route 53 alias record; nothing in the app changes.

![#fig:certwarn Browser warning for the self-signed certificate](docs/report/img/lb-cert-warning.png)

![#fig:https The app through the ALB over HTTPS: theme, owner, image version and the pod that served it](docs/report/img/lb-site-https.png)

## 6. Storage

Bucket `ci-arman-sarsenbayev-3708-files` ([`modules/storage/main.tf`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/infra/modules/storage/main.tf)):

- versioning enabled, SSE-S3 (AES256) encryption by default, Block Public Access with all four flags on, object ownership `BucketOwnerEnforced` (ACLs off);
- bucket policy `DenyInsecureTransport`: any request without TLS is denied;
- lifecycle: `items/` move to STANDARD_IA after 30 days and noncurrent versions expire after 30 days; `backups/` expire after **7 days** (variant retention); incomplete multipart uploads are aborted after 1 day.

The Learner Lab SCP denies `s3:GetBucketObjectLockConfiguration`, which the `aws_s3_bucket` resource calls on every refresh. So the bucket itself is created and deleted by two small CLI scripts inside a `terraform_data` resource, and every setting above is a normal Terraform resource. In a real account this would be one `aws_s3_bucket` block.

![#fig:s3 Versioning, encryption and Block Public Access on the bucket](docs/report/img/s3-versioning-encryption-bpa.png)

![#fig:lifecycle Lifecycle JSON: attachments to IA after 30 days, backups expire after 7 days](docs/report/img/s3-lifecycle.png)

**Presigned URLs.** Attachments are uploaded through the API into `items/<id>/`. `GET /api/items/{id}/attachment/url` returns a SigV4 presigned URL valid for 300 seconds (`PRESIGN_EXPIRES`). The link downloads the file without any AWS credentials (@fig:presigned); after the expiry the same link returns `AccessDenied: Request has expired` (@fig:expired).

![#fig:presigned A booth with an attachment: the presigned link downloads the file](docs/report/img/s3-presigned-works.png)

![#fig:expired The same link after 300 s: Request has expired](docs/report/img/s3-presigned-expired.png)

**DB disks and snapshots.** Each MySQL server has an 8 GB root disk and a separate encrypted 10 GB gp3 data disk, bind-mounted to `/var/lib/mysql`, so the VM can be replaced without losing data. A systemd timer runs `ebs-snapshot.sh` every hour: it snapshots the data disk with the `Project` tag and deletes this server's snapshots older than 7 days ([user data, snapshot script](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/infra/modules/database/user-data.sh.tftpl#L186-L218)). Both timers are visible in @fig:timers and the snapshot created by a manual run in @fig:restore.

![#fig:timers `systemctl list-timers`: hourly mysql-backup and ebs-snapshot](docs/report/img/db-backup-timers.png)

## 7. Self-hosted database

**Engine and placement.** MySQL 8.0 (Ubuntu 24.04 archive) on two t3.micro VMs with fixed IPs: **primary 10.86.20.10 in us-east-1a**, **replica 10.86.21.10 in us-east-1b**. Replication is asynchronous with **GTID** (`gtid_mode=ON`, `SOURCE_AUTO_POSITION=1`) over **TLS** (`SOURCE_SSL=1`), the replica is `super_read_only` (ADR 0003). The replica sets itself up at boot: it waits for the primary, then runs `CHANGE REPLICATION SOURCE` with the `repl` password from SSM. Lag is measured every minute and sent to CloudWatch as `ReplicaLagSeconds` (section 12).

![#fig:repl `SHOW REPLICA STATUS` on the replica: IO and SQL threads running, 0 s behind, auto position, SSL allowed](docs/report/img/db-replication-gtid-tls.png)

![#fig:readonly The replica refuses writes: `--super-read-only`](docs/report/img/db-replica-super-read-only.png)

**ClickHouse:** not required by my variant.

**Roles** ([`app/sql/mysql_roles.sql`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/app/sql/mysql_roles.sql) and the user data):

| User | Host | Grants | Denied action shown |
| --- | --- | --- | --- |
| `admin` | localhost | ALL on `campus.*` WITH GRANT OPTION (schema owner, not used by the app) | `CREATE DATABASE other_db` → ERROR 1044 (@fig:admindenied) |
| `app_rw` | `10.86.10.%`, `10.86.11.%` (app subnets) | SELECT, INSERT, UPDATE, DELETE on `campus.*` (DML only) | `DROP TABLE items` → denied (@fig:rwro) |
| `app_ro` | `10.86.10.%`, `10.86.11.%` | SELECT on `campus.*` | `INSERT INTO items` → denied (@fig:rwro) |
| `repl` | `10.86.20.%`, `10.86.21.%` (db subnets) | REPLICATION SLAVE, TLS required by the replica | |
| `dbbackup` | localhost, `auth_socket` | SELECT, SHOW VIEW, TRIGGER, LOCK TABLES on `campus.*` for `mysqldump`; no password at all | |

The app users can only connect from the app subnet, so even a stolen `app_rw` password is useless from anywhere else. The roles test in @fig:rwro was run from inside the cluster with `kubectl run` and the passwords from SSM.

![#fig:grants Grants of the three roles and a weak password rejected by `validate_password`](docs/report/img/db-grants-weak-password-rejected.png)

![#fig:admindenied The admin user works on `campus` but cannot create another database](docs/report/img/db-admin-denied-other-db.png)

![#fig:rwro From a pod: `app_rw` cannot DROP, `app_ro` cannot INSERT](docs/report/img/db-app-rw-ro-denied.png)

**Password policy.** `component_validate_password` is installed at boot with `length = 14`, `policy = MEDIUM`, `mixed_case_count = 1`, `number_count = 1`, `special_char_count = 0` (variant: symbol not required) ([user data lines 99 to 108](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/infra/modules/database/user-data.sh.tftpl#L99-L108)). `CREATE USER ... IDENTIFIED BY 'Booth2026'` fails with ERROR 1819, while the 17 character `CareerFairBooth26` without a symbol is accepted (@fig:pwvars). The app checker `POST /api/admin/check-password` uses the same values: `Booth2026` is rejected on `min_length`, `CareerFairBooth2026` passes with no symbol (@fig:pwapp). The CI test is described in section 10.

![#fig:pwvars `validate_password` variables (length 14, special 0) and ERROR 1819 for a weak password](docs/report/img/db-validate-password-vars.png)

![#fig:pwapp App checker: weak password rejected, 14+ characters without a symbol accepted](docs/report/img/app-password-checker.png)

**Backups and RPO 1 h.**

| Backup | Schedule | Where | Retention |
| --- | --- | --- | --- |
| Logical `mysqldump --single-transaction` as `dbbackup`, gzipped | hourly systemd timer | `s3://.../backups/mysql/` through the S3 endpoint | 7 days (S3 lifecycle) |
| EBS snapshot of the data disk | hourly systemd timer | EBS snapshots tagged `Project` | 7 days (script deletes older) |
| Replica | continuous | `db-b`, other zone | lag in seconds |

The worst case is losing both servers just before the next hourly run: at most 60 minutes of data, which equals the RPO. In normal operation the replica is only seconds behind, so the real RPO for a single server failure is seconds.

**Restore test.** On the primary I ran both backup services by hand, took the newest dump from S3, created a fresh database `campus_restore`, restored into it and counted the rows: **3 booths restored in 1.19 seconds**, against an RTO of 1 hour (@fig:restore). The same command on the replica is refused because the replica is read-only (@fig:readonly), which is the expected behaviour.

![#fig:restore Manual backup + snapshot run, then restore into a fresh database: 3 rows, real 0m1.190s](docs/report/img/db-backup-snapshot-restore.png)

**Failover drill.** Script [`scripts/db-failover.sh`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/scripts/db-failover.sh): write a marker row, stop the primary VM (t0), promote the replica through SSM (`STOP REPLICA; RESET REPLICA ALL; super_read_only=OFF`), patch `DB_URL` in the ConfigMap to 10.86.21.10, restart the pods, wait until the ALB answers and the marker is readable (t1). A curl loop recorded what users saw.

| Measure | Result | Target |
| --- | --- | --- |
| t0 (primary stopped) → t1 (site healthy) | **90 s** (08:28:19 → 08:29:49 UTC) | RTO 1 h |
| User-visible errors | 56 s of 503 (13:28:27 → 13:29:23 local), 46 × 503 and 1 timeout | |
| Data loss | **none**: marker `Failover marker 082816`, written 3 s before the stop, was on the new primary | RPO 1 h |
| Alerting | 5xx alarm fired (24 errors in the 08:28 minute), e-mail at 08:31:49 UTC | 5 per minute |

After a failover the old primary has to be rebuilt as a new replica before the platform is redundant again; in my setup that is `terraform apply -replace` on that instance, because the user data builds a replica from the current primary.

![#fig:failover `db-failover.sh` output: 90 s, no data loss](docs/report/img/db-failover-script.png)

![#fig:failover503 First and last 503 seen by the user](docs/report/img/db-failover-503-window.png)

**Self-hosted MySQL vs RDS**

| Aspect | My self-hosted MySQL | RDS for MySQL Multi-AZ |
| --- | --- | --- |
| Backups | I wrote two timers (dump + snapshot), lifecycle and a restore test | automated backups, point-in-time restore to the second |
| Patching | `unattended-upgrades` for the OS; MySQL minor upgrades by me | maintenance windows, AWS patches engine and OS |
| Failover | my script, 90 s, run by a human or CI | automatic, usually 60 to 120 s, DNS endpoint stays the same |
| Monitoring | my scripts push lag and connections to CloudWatch | Enhanced Monitoring and Performance Insights built in |
| Security | I configure TLS, `validate_password`, grants, NACL | same SQL grants, but TLS, encryption and network are a checkbox |
| Cost (24/7, us-east-1) | 2 × t3.micro + 36 GB gp3: about **$18 a month** | db.t3.micro Multi-AZ + 20 GB: about $26 a month, more with backups |
| Effort | high: about two days of work and the hardest bugs of the project | low: an hour of Terraform |

**Conclusion.** For a small team in production I would choose RDS: the extra few dollars buy point-in-time restore, automatic failover and patching, which are exactly the parts that took me the longest and are the easiest to get wrong. I would self-host only when I need something RDS does not allow (a special plugin or version, full control of replication), when the cost at a large scale matters more than engineer time, or, like here, when the goal is to learn how a database really works.

## 8. Identity and secrets

**Roles.** Learner Lab cannot create IAM roles, so every instance uses `LabInstanceProfile` (`LabRole`), and GitHub Actions uses the lab session keys. LabRole can do much more than my platform needs. Terraform renders the least privilege policy I would attach in a real account ([`modules/iam`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/infra/modules/iam/main.tf), output `least_privilege_policy_json`, saved as [`docs/iam/node-policy.json`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/docs/iam/node-policy.json)):

| Statement | Allows | Why |
| --- | --- | --- |
| ReadOwnSecrets | `ssm:GetParameter*` on `/ci-arman-sarsenbayev-3708/*` only | read own passwords and token at boot |
| DecryptSecretsViaSsmOnly | `kms:Decrypt` only via SSM | SecureString values are KMS encrypted |
| AttachmentsReadWrite | S3 get/put/delete on `files/items/*` | app attachments |
| BackupsWriteOnlyFromDb | S3 put/get on `files/backups/*` | dumps and restore |
| BucketHealthCheck | `s3:ListBucket` on the bucket | `/readyz` storage check |
| PullOwnImage + EcrLogin | pull from `ci-arman-sarsenbayev-3708-*` | nodes pull the app image |
| MetricsAndLogs | CloudWatch put metrics and logs | monitoring |
| OwnDbSnapshots | create/delete snapshots tagged with my `Project` | hourly snapshots |

In a real account I would split it into a node role (no backups, no snapshots) and a DB role (no ECR, no `items/*`), and use GitHub OIDC with a role that trusts only this repository instead of session keys.

![#fig:policy `terraform output`: the rendered least privilege policy](docs/report/img/iam-policy-json-output.png)

**Secrets.** All generated by `random_password` and stored only in SSM Parameter Store as **SecureString** (Secrets Manager is the course's first choice; Parameter Store is the documented fallback and has no extra cost):

| Parameter | Used by | How it is delivered |
| --- | --- | --- |
| `/…/db/admin_password` | DB servers | read at boot with the instance role |
| `/…/db/app_rw_password`, `/…/db/app_ro_password` | DB servers (create users), app | Kubernetes Secret `campus-secrets` built at deploy time, mounted as files mode 0440 for UID 10001 |
| `/…/db/repl_password` | replica | read at boot |
| `/…/app/secret_key` (48 chars) | app | same Secret, `SECRET_KEY_FILE` |
| `/…/k3s/token` (48 chars) | server and agents | written to `/etc/rancher/k3s/token` with `umask 077` (root only) |

k3s runs with `--secrets-encryption`, so Kubernetes Secrets are encrypted at rest in the datastore. The ECR pull secret is rebuilt every 6 hours from the node role, nothing is committed.

![#fig:ssm Parameters under `/ci-arman-sarsenbayev-3708/`, all SecureString](docs/report/img/iam-ssm-parameters.png)

**No secret in git, images, user data or outputs.**

- gitleaks scans the whole git history on every push (section 10); `.gitignore` excludes `*.tfstate`, `.env` and `.terraform/`.
- User data contains only parameter names (see the templates), the image has no secrets (Trivy secret scanner, @fig:trivyimage), Terraform outputs never print a password.
- Terraform state does contain the generated passwords: it lives in the S3 bucket `ci-arman-sarsenbayev-3708-tfstate` with versioning, encryption, Block Public Access and a lock file, readable only by my lab account (section 11).

**Rotation plan for `app_rw` without downtime.** (1) Create a second MySQL user `app_rw2` with the same grants and a new `random_password`, (2) write the new password to SSM, (3) rebuild `campus-secrets` and do a rolling restart: new pods use the new user while old pods still work with the old one, (4) when the rollout is done, drop the old user. Next rotation goes back from `app_rw2` to `app_rw`. With MySQL 8 the same can be done for one user with `ALTER USER ... RETAIN CURRENT PASSWORD` and `DISCARD OLD PASSWORD` after the rollout. I did not run the rotation as a stretch.

## 9. Containers and CI/CD

**Image.** Multi-stage [`Dockerfile`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/Dockerfile) on `python:3.12-slim`: dependencies are built in the first stage, the runtime stage has no compiler and runs as `USER app` (UID 10001). Registry: private ECR `ci-arman-sarsenbayev-3708-campus-app` with **immutable tags**, **scan on push** and a lifecycle policy that keeps the last 15 images. The tag is the 12-character git SHA, so a tag always means the same code. Images are built with `--provenance=false` so ECR scans a single image, not an index.

![#fig:immutable ECR image with the git SHA tag](docs/report/img/ci-immutable-tag.png)

![#fig:ecrscan ECR scan on push: 0 critical, 5 high, 2 medium in Debian packages (see section 10)](docs/report/img/ci-ecr-scan.png)

**Pipeline** ([`.github/workflows/ci.yml`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/.github/workflows/ci.yml)), on every push and pull request:

1. **lint + tests**: `ruff check`, `ruff format --check`, `pytest` (16 tests including the variant password policy test);
2. **gitleaks** on the whole history;
3. **terraform + IaC scan**: `terraform fmt -check`, `terraform validate`, Trivy config on Terraform and the Kubernetes manifests (report HIGH and CRITICAL, fail on CRITICAL);
4. **build + scan (+ push)**: build, Trivy image scan (fail on CRITICAL), push to ECR with the SHA tag (only on `main` and when `DEPLOY_ENABLED` is on);
5. **deploy to k3s**: SSM Run Command on the server runs `deploy-app.sh <tag>`, which applies the manifests and waits for `kubectl rollout status`; if the new pods never become Ready the job fails, runs `kubectl rollout undo`, and the smoke test through the ALB checks that `/info` reports the expected version.

![#fig:pipeline A green run: the three checks in parallel, then build + scan + push, then deploy](docs/report/img/ci-pipeline-green.png)

**A run blocked by a check.** To prove the checks really block, I opened a pull request `demo/policy-drift` that changed `PASSWORD_MIN_LENGTH` in the ConfigMap to 30. The password policy test failed (`assert 30 == 14`), so the lint + tests job failed and build and deploy did not start (@fig:prblocked). The PR was closed without merging.

![#fig:prblocked PR with a drifted password policy: tests fail, later jobs skipped](docs/report/img/ci-pr-blocked.png)

**Rollback.** [`.github/workflows/rollback.yml`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/.github/workflows/rollback.yml) is a `workflow_dispatch` with one input, the image tag. It redeploys that existing tag through the same SSM path and checks the version behind the ALB. I ran it with the previous tag `64c7edc9fad5`; the ALB then served exactly that version (@fig:rollbackinput, @fig:rollbackrun, @fig:rollbackver). The demo video shows the version changing with no failed requests.

![#fig:rollbackinput Rollback workflow input: the 12 character tag](docs/report/img/ci-rollback-input.png)

![#fig:rollbackrun Rollback run](docs/report/img/ci-rollback-run.png)

![#fig:rollbackver The ALB serves the rolled back version](docs/report/img/ci-rollback-version.png)

**How CI authenticates.** The proper way is GitHub OIDC with an IAM role that trusts only this repository. Learner Lab cannot create IAM roles or OIDC providers, so after each `Start Lab` my script [`scripts/gh-lab-secrets.sh`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/scripts/gh-lab-secrets.sh) copies the three short-lived session values into encrypted GitHub repository secrets and sets `DEPLOY_ENABLED=true`; `gh-lab-secrets.sh off` turns deploys off at the end of a session. The keys die with the lab session (about 4 hours), are never printed and are never in the repository. The cluster API stays private because the deploy goes through SSM (ADR 0005).

![#fig:ghsecrets Secrets set by the script; the values are never shown](docs/report/img/iam-repo-secrets.png)

## 10. Security checks: findings table

| Check | Tool | Finding | Severity | Status (fixed / accepted + why) |
| --- | --- | --- | --- | --- |
| Secret scan | gitleaks 8.18.4, whole history, every push | no leaks; allowlist only for `tests/`, `.env.example` and provider checksums in `.terraform.lock.hcl` | none | passing; real secrets are generated by Terraform and live only in SSM |
| Image scan | Trivy (fail on CRITICAL, `ignore-unfixed`) + ECR scan on push | Trivy: 0 fixable vulnerabilities, 0 secrets (@fig:trivyimage). ECR: 0 critical, 5 high, 2 medium in Debian base packages (for example `util-linux` and `dpkg`) with no fixed version yet | HIGH | **accepted**: no patched package exists in Debian 13 yet; the next base image rebuild picks up the fix; the app runs non-root with a read-only root filesystem, which limits these local privilege issues |
| IaC scan | Trivy config on `infra/` and `deploy/k8s/` | AWS-0131 root block device not encrypted on the k3s server and DB instances (@fig:aws0131) | HIGH | **fixed**: explicit `root_block_device { encrypted = true }` |
| IaC scan | same | AVD-AWS-0107 public ingress on the ALB SG | HIGH | **accepted**: only 80 and 443 on the public website, nothing else |
| IaC scan | same | AVD-AWS-0104 egress to `0.0.0.0/0` on nodes and DB | CRITICAL | **accepted**: outbound only through the NAT for patches, ECR, SSM, S3 and CloudWatch; inbound is closed and the DB tier has a NACL |
| IaC scan | same | AVD-AWS-0105 NACL ingress from `0.0.0.0/0` | MEDIUM | **accepted**: only the ephemeral reply ports 1024 to 65535 that a stateless NACL needs; 3306 from anywhere is denied by rule 190 before it |
| IaC scan | same | AWS-0053 internet-facing ALB | HIGH | **accepted**: the ALB is the website on purpose; targets are private |
| IaC scan | same | AWS-0095 SNS topic not encrypted | HIGH | **accepted**: the topic only carries alarm names and values; encrypting it for CloudWatch needs a customer managed KMS key ($1 a month); in production I would add it |
| IaC scan | same | KSV-0109 "secret in ConfigMap" | HIGH | **false positive**: the keys `PASSWORD_MIN_LENGTH` and `PASSWORD_REQUIRE_SYMBOL` contain policy values (14, no), not secrets |
| Password policy | MySQL `validate_password` + app checker + CI test | weak `Booth2026` rejected by MySQL (ERROR 1819) and by the app; [`tests/test_password_policy.py`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/tests/test_password_policy.py) checks that tfvars, the password generator, the MySQL user data and the ConfigMap all use 14 / no symbol | none | passing; a PR with a drifted value was blocked (@fig:prblocked) |
| Network review | manual, section 3 table | no `0.0.0.0/0` inbound except ALB 80/443; no port 22; 3306 reachable only from the app tier (tested) | none | ok |
| Storage review | manual | bucket private (BPA on, ACLs off, TLS-only policy), SSE-S3; all EBS disks encrypted; state bucket private and encrypted | none | ok |
| IAM review | manual, section 8 | LabRole is far wider than needed | MEDIUM | **accepted lab limitation**: ideal least privilege policy written and documented |
| TLS | manual | HTTPS on the ALB with TLS 1.2/1.3 policy, HTTP → 301; certificate is self-signed | LOW | **accepted**: no domain in the lab; ACM + Route 53 with a domain |

Every accepted Trivy finding is listed with the same reason in [`.trivyignore`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/.trivyignore), so the CI gate keeps failing on anything new. After these changes the IaC scan reports **0 findings in every target** (@fig:trivyzero).

![#fig:aws0131 Trivy before the fix: AWS-0131 on the cluster and database modules](docs/report/img/sec-trivy-aws-0131.png)

![#fig:trivyzero Trivy IaC report summary after the fix: 0 in every target](docs/report/img/sec-trivy-iac-zero.png)

![#fig:trivyimage Trivy image scan: 0 vulnerabilities and 0 secrets](docs/report/img/ci-trivy-image.png)

## 11. Infrastructure as Code

**Module structure**

```
infra/
├── bootstrap/main.tf        state bucket (created once, kept until after the defense)
├── backend.tf               S3 backend + use_lockfile
├── versions.tf providers.tf variables.tf outputs.tf
├── terraform.tfvars         all variant values, no secrets
├── main.tf                  wires the modules
└── modules/
    ├── network/             VPC, 6 subnets, IGW, NAT, routes, S3 endpoint, db NACL
    ├── security/            3 security groups chained by reference
    ├── storage/             bucket, versioning, encryption, BPA, lifecycle, TLS policy
    ├── secrets/             random passwords + SSM SecureString parameters
    ├── iam/                 LabInstanceProfile + rendered least privilege policy
    ├── database/            MySQL primary + replica, data disks, user data
    ├── registry/            ECR, immutable tags, scan on push, lifecycle
    ├── alb/                 ALB, self-signed cert in ACM, listeners, target group
    ├── cluster/             k3s server, agent launch template, ASG, scaling policy
    └── monitoring/          SNS, 5 alarms, dashboard, log groups, SSM associations, saved queries
deploy/k8s/                  namespace, ConfigMap, Deployment, Service, Ingress, HPA, PDB, Prometheus, Grafana
```

**State.** Remote state in S3 bucket `ci-arman-sarsenbayev-3708-tfstate` (created by `infra/bootstrap`) with versioning, encryption, Block Public Access, and **native S3 locking** (`use_lockfile = true`, Terraform 1.10+), so two runs cannot write at once. The state contains generated passwords, so it is never committed (`.gitignore`) and only my lab account can read the bucket.

![#fig:bootstrap Bootstrap: the state bucket is created first](docs/report/img/iac-bootstrap.png)

![#fig:init `terraform init` with the S3 backend](docs/report/img/iac-init-s3-backend.png)

**fmt / validate in CI.** The `terraform + IaC scan` job runs `terraform fmt -check -recursive` and `terraform validate` on every push. It caught me once: after a late change to the dashboard I forgot `terraform fmt`, the job failed with exit code 3, and the next commit fixed it.

**Reproducibility: destroy → apply.** On 17 December I destroyed everything and rebuilt the platform from code:

- `terraform apply` from scratch: **4 min 32 s**. The first run stopped on one error: the CloudWatch agent had re-created the log group `/ci-arman-sarsenbayev-3708/app` while the old VMs were being destroyed, so Terraform found it already existing (@fig:loggroup). I deleted the stale groups, ran apply again (4 added, 3 changed), and fixed the root cause: the VM modules now `depends_on` the monitoring module, so destroy removes the VMs before the log groups.
- All five VMs finished their user data without manual steps (@fig:rebuilt) and the cluster was Ready with nodes in both zones (@fig:nodesrebuilt); one CI push redeployed the app.
- `terraform destroy` at the end: my laptop shut down in the middle of the first destroy. Running `terraform destroy` again simply continued from the state: it removed the last resource in **44 s** (@fig:destroy). This is a nice proof that the code is idempotent.

![#fig:loggroup Rebuild: log group already exists (fixed with depends_on)](docs/report/img/iac-rebuild-log-group-error.png)

![#fig:rebuilt Rebuild: all VMs report `done` for their user data](docs/report/img/iac-rebuild-all-done.png)

![#fig:nodesrebuilt Nodes after the rebuild](docs/report/img/k8s-nodes-after-rebuild.png)

## 12. Monitoring and logging

The split is described in ADR 0006: CloudWatch for alarms, logs and infrastructure, Prometheus + Grafana inside the cluster for app and pod metrics.

**Dashboards.**

- CloudWatch dashboard `ci-arman-sarsenbayev-3708` ([`monitoring/dashboard.tf`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/infra/modules/monitoring/dashboard.tf)): ALB requests, 5xx per minute with the alarm line at 5, target response time p95, healthy and unhealthy targets, node CPU per instance with the 70 % line, ASG instance count, MySQL `ReplicaLagSeconds` and `Connections`, alarm status and the app 5xx from the pod logs (@fig:cwdash1, @fig:cwdash2).
- Grafana 12.3 (Deployment in the `monitoring` namespace, Prometheus chart 31.3.1 installed by a k3s HelmChart) reached only through an SSM port forward: RED metrics from `/metrics` (rate by route, 5xx ratio, p95 duration), HPA replicas, pod CPU and restarts, node CPU and memory from node-exporter (@fig:grafanared, @fig:grafananodes, @fig:grafanaload).
- DB metrics: a small script on each DB server (installed by an SSM association) sends `Connections` and `ReplicaLagSeconds` to the `Platform/MySQL` namespace every minute; it sends 999999 when replication is broken so the alarm fires. Disk usage comes from the CloudWatch agent.

![#fig:cwdash1 CloudWatch dashboard, top: ALB, 5xx, latency, targets](docs/report/img/mon-cw-dashboard-1.png)

![#fig:cwdash2 CloudWatch dashboard, bottom: node CPU with the 70 % line, MySQL lag and connections](docs/report/img/mon-cw-dashboard-2.png)

![#fig:grafanared Grafana: app RED metrics from `/metrics`](docs/report/img/mon-grafana-red.png)

![#fig:grafananodes Grafana: node CPU and memory](docs/report/img/mon-grafana-nodes.png)

**Alerts** (SNS topic → e-mail), [`monitoring/main.tf`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/infra/modules/monitoring/main.tf):

| Alarm | Metric | Threshold |
| --- | --- | --- |
| `node-cpu-above-70` | EC2 CPUUtilization per node | > 70 % (variant `alert_cpu_pct`) |
| `5xx-above-5-per-min` | ALB target 5xx + ELB 5xx (metric math) | > 5 per minute (variant `alert_5xx_per_min`) |
| `unhealthy-targets` | ALB UnHealthyHostCount | > 0 |
| `p95-latency-above-0.5s` | ALB TargetResponseTime p95 | > 0.5 s |
| `mysql-replica-lag` | Platform/MySQL ReplicaLagSeconds | > 300 s (far inside RPO 1 h) |

**Firing and resolving.** In M6 I stopped MySQL on the primary for a few minutes: `5xx` and `unhealthy-targets` went to ALARM (@fig:alarmsin), the dashboard showed the outage (@fig:outage), then after `systemctl start mysql` both went back to OK with an e-mail (@fig:okemail, @fig:alarmsok). Stopping replication on the replica fired the `mysql-replica-lag` alarm with an e-mail (@fig:lagemail). During the failover drill the 5xx alarm fired again (@fig:failoveremail).

![#fig:alarmsin Alarms in ALARM while MySQL is stopped](docs/report/img/mon-alarms-in-alarm.png)

![#fig:outage Dashboard during the outage](docs/report/img/mon-dashboard-outage.png)

![#fig:lagemail Replica lag alarm e-mail](docs/report/img/mon-replica-lag-email.png)

![#fig:okemail 5xx alarm back to OK (e-mail)](docs/report/img/mon-5xx-ok-email.png)

![#fig:alarmsok All five alarms OK again](docs/report/img/mon-alarms-ok.png)

![#fig:failoveremail 5xx ALARM e-mail during the failover drill (address hidden)](docs/report/img/db-failover-5xx-alarm-email.png)

**Centralized logs.** The CloudWatch agent is installed on every VM by an **SSM State Manager association** that targets the `Project` tag, so new ASG nodes get it automatically (@fig:assoc). It ships the pod JSON logs (`/var/log/pods/career-fair_campus-app-*/app/*.log`) to `/ci-arman-sarsenbayev-3708/app`, the MySQL error log to `/…/mysql` and user data plus syslog to `/…/system`, with 7 day retention.

![#fig:assoc SSM associations: CloudWatch agent and MySQL metrics, Success](docs/report/img/mon-ssm-associations.png)

**Saved query that follows one request_id.** Three saved Logs Insights queries are created by Terraform: `trace-one-request-id`, `5xx-per-minute` and `mysql-errors`. I sent a request with my own header `X-Request-ID: demo-arman-42`; the trace query shows its log line with the node, path, method, status and duration (@fig:trace). The `5xx-per-minute` query showed the 07:21 to 07:28 outage from the alarm test, and `mysql-errors` shows the MySQL error log in the same place (@fig:mysqllogs). ALB access logs are not enabled (they need a bucket policy for the ELB account and cost storage), so the trace starts at the app; the request_id is generated by the app if the client does not send one.

![#fig:tracequery Saved query `trace-one-request-id`](docs/report/img/mon-trace-query.png)

![#fig:trace Result: one request followed by its request_id](docs/report/img/mon-trace-result.png)

![#fig:mysqllogs MySQL error log in CloudWatch Logs](docs/report/img/mon-mysql-errors.png)

## 13. High availability, Well-Architected and cost

**Zone failure drill (zone b).** With a request counter on `/readyz` running every 0.3 s, I drained the agent in us-east-1b (`ip-10-86-11-59`): the app pod, Grafana and kube-state-metrics were evicted and rescheduled in zone a (@fig:zonedrain). Then I removed `app-b` from the ASG subnets: the ASG launched a new agent `i-02ebcc1e15e9339ac` in zone a and terminated `i-019be65ea7f3e1397` in zone b (@fig:asg). Result: **414 × 200 and 2 × 000** (two timeouts, 0.5 %) during the whole drill, so the platform kept serving with one zone gone (@fig:zonecounter). The ALB stayed in both public subnets, and the DB primary was in zone a; in a real zone a outage the DB failover from section 7 would be added. Afterwards I put `app-b` back into the ASG.

![#fig:zonedrain Zone b drain: pods rescheduled to zone a, node NotReady/SchedulingDisabled](docs/report/img/k8s-zone-b-drain.png)

![#fig:asg ASG with zone a only: launches a replacement in zone a, terminates the zone b instance](docs/report/img/k8s-asg-zone-a-only.png)

![#fig:zonecounter User impact during the zone drill: 414 × 200, 2 × 000](docs/report/img/k8s-zone-counter.png)

**Well-Architected review**

*Operational excellence.* Everything is code: 10 Terraform modules, manifests, user data and CI in one public repository; a full rebuild takes one `terraform apply`. Runbooks are scripts (`release.sh`, `db-failover.sh`, `gh-lab-secrets.sh`) and the drills were rehearsed and measured. Changes go through CI with lint, tests and scans; deploys and rollbacks are one click.

*Security.* Three tiers with SG chaining by reference and a NACL on the DB subnets, no SSH, IMDSv2, encryption on every disk, the bucket and the state, secrets only in SSM SecureString, Kubernetes Secrets encrypted at rest, non-root containers with a read-only filesystem, and four automated checks in CI (gitleaks, Trivy image, Trivy IaC, password policy test). The weak spot is LabRole; the least privilege policy is written down for a real account.

*Reliability.* Two zones for the ALB, the nodes and the database; two app replicas spread by zone with a PDB; health checks on `/readyz`; HPA and ASG self-healing. Measured: zone drill 0.5 % failed checks, DB failover 90 s with no data loss, restore 1.19 s, all far inside RTO 1 h and RPO 1 h. The single NAT gateway and the single k3s server are known single points of failure (ADR 0001, 0002).

*Performance efficiency.* The load test kept p95 at 360 ms at 40 requests per second with the HPA adding pods at 60 % CPU. S3 traffic goes through the gateway endpoint, and instance sizes were chosen from the load test (t3.small nodes, t3.micro DB).

*Cost optimization.* See the list below: k3s instead of EKS, one NAT, small instances, lifecycle rules and, most important, destroying the platform after every session.

*Sustainability.* Nothing runs when I am not working: the platform lived only for the build sessions and drills and is destroyed now. Small burstable instances, scale in to 2 replicas when idle, short log retention and lifecycle expiry avoid storing data nobody needs. Graviton (t4g) instances would be the next step: about 20 % cheaper and more energy efficient, but the k3s and MySQL images would need an arm64 test.

**Cost.**

*Estimate for running 24/7 for a month* in the AWS Pricing Calculator ([shared estimate](https://calculator.aws/#/estimate?id=ca9006cb3a4cae4755fbe3345cce217809580adc)), us-east-1, on-demand:

| Item | Configuration | Per month |
| --- | --- | --- |
| EC2 k3s nodes | 3 × t3.small, 730 h, 3 × 20 GB gp3 | $50.35 |
| EC2 MySQL | 2 × t3.micro, 730 h, 2 × 8 GB gp3 | $16.46 |
| EBS MySQL data + snapshots | 2 × 10 GB gp3, daily snapshots in the calculator | $4.10 |
| Application Load Balancer | 1 ALB, low LCU usage | $16.66 |
| Public IPv4 | 3 addresses (NAT EIP + 2 ALB) | $10.95 |
| CloudWatch | 15 metrics, 5 alarms, 1 dashboard, 1 GB logs | $5.50 |
| S3 + ECR | 1 GB + 0.5 GB | $0.10 |
| **Calculator total** | | **$104.12** |
| NAT gateway (added by hand) | 730 h × $0.045 + 10 GB × $0.045 | $33.30 |
| **Total 24/7** | | **about $137.42 a month ($1,649 a year)** |

The calculator's new VPC form does not let me enter one zonal NAT gateway without also pricing a "Regional NAT Gateway" in three zones, so I priced the NAT by hand with the public price from the VPC pricing page. The calculator uses daily snapshots because it cannot model hourly snapshots with 7 day retention; my real snapshots are incremental and small, so the order of magnitude is the same.

![#fig:calc Pricing Calculator summary: $104.12 a month without the NAT gateway](docs/report/img/cost-calculator-summary.png)

![#fig:calcservices Pricing Calculator services](docs/report/img/cost-calculator-services.png)

*Actual spend.* Learner Lab shows **Used $0.8 of $50** (@fig:labspend), and the Budgets page shows last month's cost as $0.69. The lab updates this counter with a delay of several hours, so the real number for the project period is a bit higher, but it is clearly far below the $15 cap, because the platform only existed while I was working on it.

*Budget alert at the cap.* AWS Budgets was available in my lab, so I created a monthly cost budget `ci-arman-sarsenbayev-3708-budget` of **$15.00** with e-mail alerts at 85 % actual, 100 % actual and 100 % forecasted (@fig:budget).

![#fig:labspend Learner Lab spend counter](docs/report/img/cost-learner-lab-spend.png)

![#fig:budget Budget at the variant cap of $15](docs/report/img/cost-budget-15.png)

*Optimizations applied (and next ones):*

1. **k3s on EC2 instead of EKS**: saves the $73 a month control plane (ADR 0002).
2. **One NAT gateway instead of two** plus a free S3 gateway endpoint for backups, attachments and image layers: saves about $33 a month (ADR 0001).
3. **Rightsizing**: t3.micro for MySQL and t3.small for nodes, chosen from the load test; HPA scales in to 2 replicas when idle.
4. **Lifecycle and retention**: attachments to STANDARD_IA after 30 days, backups and snapshots deleted after 7 days, logs kept 7 days, ECR keeps 15 images.
5. **Destroy after every session**: this is the biggest one. 24/7 the platform costs about $137 a month, nine times the budget; living only during work sessions it cost under one dollar.
6. Next: Graviton t4g instances (about 20 % cheaper, t4g.small free trial until the end of 2026), a NAT instance or IPv6 egress for a lab, and Savings Plans for a real 24/7 deployment.

**Teardown proof.** After the last session I disabled deploys (`gh-lab-secrets.sh off`), ran `terraform destroy`, deleted the 10 hourly EBS snapshots (they are created by the DB servers, not by Terraform, so destroy does not own them) and checked every billable resource type. Nothing is left except the state bucket, which I keep until the defense in case I am asked to run `terraform apply` live; after grading I will destroy `infra/bootstrap` too.

![#fig:destroy `terraform destroy` complete (second run after the interrupted one)](docs/report/img/iac-destroy-time.png)

![#fig:teardown Teardown check: no EC2, NAT, ALB, EIP, volumes or snapshots; only the tfstate bucket](docs/report/img/teardown-clean.png)

## 14. Reflection

**The hardest problem: agents that could not join the cluster.** After one rebuild the k3s agents kept failing with `not authorized`, while the server looked healthy. The cause was three steps away from the symptom. At boot the server installs the AWS CLI with snap; that day the Snap Store answered with a 408 timeout, so `aws` did not exist, the command that reads the join token from SSM failed silently, and the token file stayed **empty**. k3s saw an empty token file and simply generated its own random token, while the agents used the real one from SSM. To find it I compared SHA-256 hashes instead of printing secrets: the SSM value started with `894b…`, the server's file was `e3b0…`, which is the hash of an empty string, and the server's actual token was `99ae…`. Then I hit a second trap: a newer aws-cli snap also wrote empty output when its stdout was redirected to a file. The fix in [`server.sh.tftpl`](https://github.com/armansarsenbayev/career-fair-cloud-platform/blob/main/infra/modules/cluster/server.sh.tftpl): retry the snap install, stop the script with an error if `/snap/bin/aws` is still missing, read the token into a variable first, check that it is at least 32 characters, and only then write it to the file with `umask 077`. The lesson for me: a startup script must fail loudly, not continue with an empty value, and comparing hashes is a safe way to debug secrets.

Other problems worth mentioning: Learner Lab limits (object lock SCP on S3, no IAM roles, no Reachability Analyzer, tags with brackets rejected by SSM), the replica that was interrupted by an in-place modify during the rebuild, the log group that the CloudWatch agent re-created during destroy, and the first failover script that hung for 11 minutes because `terraform output` took over two minutes in WSL; version 2 finds everything with the AWS CLI instead.

**What I would do differently / next.**

- Start with a clean destroy → apply test earlier; most of my bugs only appeared on a fresh build, never on the warm one.
- Bake an AMI with Packer (AWS CLI, MySQL, k3s binaries) instead of installing at boot: faster boots and no dependency on the Snap Store.
- In a real account: GitHub OIDC with a dedicated role, separate node and DB roles, Secrets Manager with automatic rotation, an ACM certificate with a domain, a second NAT gateway and three k3s servers (or EKS).
- Automatic DB failover (Orchestrator or MySQL InnoDB Cluster) and rebuilding the old primary as a replica with one command.
- ALB access logs to S3 so the request_id trace starts at the load balancer.

**Sources and tools used.**

- Course materials: final project brief, rubric, report template, Free Tier Guide, Learner Lab Readme.
- Documentation: Terraform AWS provider 6.x, k3s documentation (installation options, secrets encryption), Kubernetes documentation (topology spread constraints, HPA, PDB), MySQL 8.0 reference manual (GTID replication, `validate_password`), AWS documentation for ALB, VPC, S3, SSM, CloudWatch agent and Logs Insights, Trivy and gitleaks documentation, k6 documentation, AWS Pricing Calculator and the AWS pricing pages.
- Tools: Terraform 1.10+, AWS CLI v2, Docker, GitHub Actions, kubectl, k6, Grafana, WSL Ubuntu on Windows.
- AI assistant: I used Claude (Anthropic) as a tutor and pair programmer: to plan the milestones, explain unfamiliar parts (NACL ordering, GTID, topology spread), draft Terraform, scripts and manifests that I then ran, tested and fixed with it step by step, check my screenshots against the checklist, and help structure and edit this report. All commands were run by me on my own Learner Lab account, every result in this report comes from my own runs, and I can explain every file in the repository.
