# ADR 0001: One NAT gateway for both zones

**Status:** accepted

## Context
The app and db subnets are private, but the nodes and the database servers
still need outbound internet access: OS security updates, the k3s installer,
the SSM agent and CloudWatch. AWS's textbook layout is one NAT gateway per
zone, so a zone failure does not cut off egress for the other zone.
A NAT gateway costs about $0.045 per hour plus $0.045 per GB, that is about
$33 a month each. My variant budget is $15 a month.

## Decision
One NAT gateway in `public-a`, shared by both zones (`rt-app` and `rt-db`
route `0.0.0.0/0` to it). An S3 **gateway endpoint** (free) carries all S3
traffic (backups, attachments, ECR image layers), so most bytes skip the NAT.

## Alternatives considered
| Option | Cost per month | Why not |
| --- | --- | --- |
| Two NAT gateways, one per zone | about $66 | Four times my whole budget |
| NAT instance (t4g.nano + iptables) | about $4 | Cheaper, but one more VM to patch and make highly available; the course asks for a NAT gateway |
| No NAT, everything in public subnets | $0 | Breaks the 3-tier design: nodes and DB would have public IPs |

## Consequences
- Saves about $33 a month compared with two gateways.
- Zone a is a single point of failure **for outbound traffic only**. Inbound
  traffic (ALB in both zones) keeps working if zone a fails; nodes in zone b
  only lose the ability to download updates and new images until zone a is
  back. Pods that are already running keep serving.
- In a real production account with a bigger budget I would add a second NAT
  gateway in `public-b` and a second app/db route table (a one-line change in
  the network module).
