# ADR 0003: MySQL primary + replica with async GTID replication

**Status:** accepted

## Context
The variant asks for a self-hosted MySQL with a primary and a replica in
different zones, RPO 1 h and RTO 1 h. RDS is not allowed.

## Decision
- MySQL 8.0 from the Ubuntu 24.04 archive on two t3.micro VMs: primary in
  `db-a` (10.86.20.10), replica in `db-b` (10.86.21.10). Fixed private IPs, so
  the app and the replica always know the address without service discovery.
- **Asynchronous replication with GTID** (`gtid_mode=ON`,
  `SOURCE_AUTO_POSITION=1`) over TLS (`SOURCE_SSL=1`). The replica is
  `super_read_only`.
- Data on a separate encrypted gp3 EBS volume per server, bind-mounted to
  `/var/lib/mysql`, so a VM can be replaced without losing data.
- Backups: hourly `mysqldump` to S3 and hourly EBS snapshots, kept 7 days.
- Failover is **manual / scripted**: stop the primary, promote the replica
  (`STOP REPLICA; RESET REPLICA ALL; super_read_only=OFF`), point the app's
  `DB_HOST` to 10.86.21.10.

## Alternatives considered
| Option | Why not |
| --- | --- |
| Semi-synchronous replication | Zero data loss, but every commit waits for the other zone; more moving parts on 1 GiB VMs. Async + GTID already gives a replica that is seconds behind, far inside RPO 1 h |
| Group Replication / InnoDB Cluster | Needs 3 nodes for quorum and MySQL Router: triple the cost and complexity |
| Automatic failover (Orchestrator, MHA) | Another service to run and secure; RTO 1 h allows a scripted manual failover |
| RDS Multi-AZ | Not allowed by the course; compared in the report |

## Consequences
- RPO in practice is the replication lag (seconds); the hourly dump covers the
  case where both servers are lost.
- After a failover the old primary must be rebuilt as a new replica before
  the platform is redundant again.
- With GTID, re-pointing a replica needs no binlog file/position math.
