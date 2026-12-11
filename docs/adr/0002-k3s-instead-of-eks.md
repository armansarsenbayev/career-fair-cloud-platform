# ADR 0002: k3s on autoscaled VMs instead of EKS

**Status:** accepted

## Context
My variant says `cluster = managed-k8s-if-credits`. I build the project in the
AWS Academy Learner Lab, which has a small shared credit and no way to add
more. The variant budget is $15 a month.

An EKS control plane alone costs $0.10 per hour, about $73 a month, before any
worker node. The assignment FAQ says: "Learner Lab students with this variant
may fall back to k3s-on-autoscaled-vms and say so in the report", and that it
is graded the same.

## Decision
Build `k3s-on-autoscaled-vms`:
- one k3s **server** VM (control plane) in `app-a`, created from a launch
  template;
- k3s **agents** in an Auto Scaling Group (min 2, max 4) across `app-a` and
  `app-b`, from a launch template whose user data joins the cluster at boot.
  The join token is read from SSM Parameter Store, never hard-coded;
- the ALB forwards to the Traefik ingress NodePort on the nodes.

## Alternatives considered
| Option | Why not |
| --- | --- |
| EKS with a managed node group | $73/month control plane, about five times the budget |
| k3s-fixed-3-nodes | No node-level autoscaling; ASG gives self-healing and target tracking for free |
| Local kind / k3d | Capped at half the points (rubric) and not a real cloud platform |

## Consequences
- The control plane is mine to run: one server node is a single point of
  failure for the Kubernetes API (running pods keep serving if it goes down).
  In production I would run 3 servers with embedded etcd, or use EKS.
- I upgrade and patch k3s myself (pinned version in the launch template).
- The rest of the design (Deployment, HPA, Ingress, probes, rollouts) is the
  same Kubernetes API, so moving to EKS later only changes the cluster module.
