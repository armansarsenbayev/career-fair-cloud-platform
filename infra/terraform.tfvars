# Personal variant: CSS4005 final project, Sarsenbayev Arman (s23069008).
# One file with every variant value. No secrets here: passwords are generated
# by random_password and stored in SSM Parameter Store.

theme                   = "Career fair booths"
resource_prefix         = "ci-arman-sarsenbayev-3708"
vpc_cidr                = "10.86.0.0/16"
traffic_pattern         = "steady"
rpo_minutes             = 60
rto_minutes             = 60
monthly_budget_usd      = 15
db_engine               = "mysql"
clickhouse_required     = false
cluster_variant         = "managed-k8s-if-credits"
cluster                 = "k3s-on-autoscaled-vms" # Learner Lab fallback, docs/adr/0002
hpa_cpu_target          = 60
password_min_length     = 14
password_require_symbol = false
alert_cpu_pct           = 70
alert_5xx_per_min       = 5
backup_retention_days   = 7

owner = "Sarsenbayev Arman (s23069008)"
