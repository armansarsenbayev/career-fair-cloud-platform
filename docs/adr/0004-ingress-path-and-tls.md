# ADR 0004: Ingress path ALB -> Traefik NodePort, self-signed TLS on the ALB

**Status:** accepted

## Context
The app runs in k3s on private nodes. Users must reach it over HTTPS through
a cloud load balancer in two zones, and the load balancer must only send
traffic to pods that are really ready. I have no domain name in the lab.

## Decision
- **Path:** internet → ALB (`:443`, public subnets a+b) → target group on
  **NodePort 30080** of every node (server + ASG agents) → **Traefik** (the
  ingress controller that ships with k3s, 2 replicas) → `Ingress` → `Service`
  → pods.
- **Health check:** `/readyz` through that same path, so a node is healthy for
  the ALB only when Traefik, a ready pod, MySQL and S3 all answer.
- **TLS:** terminated on the ALB with a **self-signed certificate** generated
  by Terraform (`tls` provider) and imported into ACM; port 80 redirects to
  443; policy `ELBSecurityPolicy-TLS13-1-2-2021-06`. Inside the VPC the hop
  ALB → node is plain HTTP on a port only the ALB security group can reach.

## Alternatives considered
| Option | Why not |
| --- | --- |
| AWS Load Balancer Controller (ALB per Ingress, IP targets) | Needs an IAM role for the controller (IRSA/OIDC); Learner Lab cannot create roles |
| `Service type: LoadBalancer` with klipper (servicelb) | Binds host ports on nodes, no AWS ALB, no health-checked HTTPS |
| ACM public certificate | Needs a domain for DNS validation |
| TLS all the way to the pod | More certificates to manage; the hop is inside a private subnet behind SG chaining |

## Consequences
- Browsers show a certificate warning (documented in the report). With a real
  domain I would request an ACM certificate (DNS validation) and add a Route 53
  alias: one resource change, no app change.
- Any node can receive traffic even if it runs no app pod; kube-proxy forwards
  it. Losing a node only removes one target.
