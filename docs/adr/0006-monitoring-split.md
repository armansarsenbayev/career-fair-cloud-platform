# ADR 0006: CloudWatch for alerts and logs, Prometheus + Grafana for the cluster

**Status:** accepted

## Context
The project needs dashboards for the load balancer, the app's RED metrics,
nodes, pods/HPA and the database; at least 4 alerts that reach a person;
centralized logs; and a way to follow one `request_id`. Learner Lab has no
EKS Container Insights and the budget is $15/month.

## Decision
- **CloudWatch** for everything AWS already measures and for alerting:
  ALB metrics, EC2 CPU, 5 alarms -> SNS -> e-mail, a dashboard in Terraform.
  The **CloudWatch agent** on every VM (installed by an SSM State Manager
  association, so new ASG nodes get it automatically) adds node memory/disk
  and ships logs: app pod JSON logs, the MySQL error log, boot logs.
  A 1-minute script on the DB servers sends `Connections` and
  `ReplicaLagSeconds`. Saved Logs Insights queries trace one `request_id`.
- **Prometheus + Grafana in the cluster** for what CloudWatch cannot see
  without Container Insights: the app's `/metrics` (rate, errors, p95),
  pod restarts, HPA replicas, per-node CPU/memory. Prometheus comes from the
  k3s Helm controller (pinned chart 31.3.1); Grafana is a plain Deployment
  with the dashboard as code.
- **Grafana is not public:** NodePort 30300 is open only inside the nodes
  security group; I reach it with an IAM-authenticated SSM port-forward.

## Alternatives considered
| Option | Why not |
| --- | --- |
| Everything in Prometheus + Alertmanager | Alerts would die with the cluster they watch; e-mail needs SMTP |
| Container Insights / ADOT | Needs EKS or extra IAM roles; more cost |
| Grafana behind the public ALB | Another internet-facing login to protect |
| Fluent Bit DaemonSet for logs | One more component; the CloudWatch agent is already on every node |

## Consequences
- Two places to look: CloudWatch (infrastructure + alarms + logs) and Grafana
  (app + Kubernetes). Both are code in the repo.
- Prometheus keeps 2 days in memory only; long-term history is CloudWatch.
