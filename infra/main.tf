# Root module: wires the platform modules together.
# M2: network, security groups, storage, secrets, IAM. M3: database.
# M4: registry, load balancer, k3s cluster. M6 adds monitoring.

module "network" {
  source = "./modules/network"

  prefix   = var.resource_prefix
  vpc_cidr = var.vpc_cidr
  azs      = var.azs
}

module "security" {
  source = "./modules/security"

  prefix    = var.resource_prefix
  vpc_id    = module.network.vpc_id
  node_port = var.node_port
}

module "storage" {
  source = "./modules/storage"

  prefix                = var.resource_prefix
  region                = var.region
  backup_retention_days = var.backup_retention_days
}

module "secrets" {
  source = "./modules/secrets"

  prefix                  = var.resource_prefix
  password_min_length     = var.password_min_length
  password_require_symbol = var.password_require_symbol
}

module "iam" {
  source = "./modules/iam"

  prefix       = var.resource_prefix
  region       = var.region
  bucket_arn   = module.storage.bucket_arn
  ssm_path_arn = module.secrets.path_arn
}

# M3: self-hosted MySQL primary (db-a) + replica (db-b)
module "database" {
  source = "./modules/database"

  prefix = var.resource_prefix
  region = var.region
  subnets = {
    for name, s in module.network.subnets :
    trimprefix(name, "db-") => { id = s.id, cidr = s.cidr, az = s.az } if s.tier == "db"
  }
  app_cidrs               = [for s in module.network.subnets : s.cidr if s.tier == "app"]
  security_group_id       = module.security.db_sg_id
  instance_profile_name   = module.iam.instance_profile_name
  bucket                  = module.storage.bucket_name
  password_min_length     = var.password_min_length
  password_require_symbol = var.password_require_symbol
  backup_retention_days   = var.backup_retention_days
  instance_type           = var.db_instance_type

  # NAT routes must exist before apt runs at boot, and the passwords must be
  # in SSM before the boot script reads them.
  depends_on = [module.network, module.secrets, module.monitoring]
}

# M4: container registry, load balancer, k3s cluster
locals {
  # steady traffic: node target a bit below the CPU alarm (70 % -> 60 %)
  node_cpu_target = var.alert_cpu_pct - 10
}

module "registry" {
  source = "./modules/registry"
  prefix = var.resource_prefix
}

module "alb" {
  source = "./modules/alb"

  prefix            = var.resource_prefix
  theme             = var.theme
  vpc_id            = module.network.vpc_id
  public_subnet_ids = module.network.subnet_ids_by_tier["public"]
  security_group_id = module.security.alb_sg_id
  node_port         = var.node_port
}

module "cluster" {
  source = "./modules/cluster"

  prefix = var.resource_prefix
  region = var.region
  subnets = {
    for name, s in module.network.subnets :
    trimprefix(name, "app-") => { id = s.id, cidr = s.cidr, az = s.az } if s.tier == "app"
  }
  security_group_id     = module.security.nodes_sg_id
  instance_profile_name = module.iam.instance_profile_name
  bucket                = module.storage.bucket_name
  ecr_repository_url    = module.registry.repository_url
  ecr_registry          = module.registry.registry
  target_group_arn      = module.alb.target_group_arn
  node_cpu_target       = local.node_cpu_target

  depends_on = [module.network, module.secrets, module.monitoring]
}

# M6: CloudWatch alarms, dashboard, logs, CloudWatch agent (SSM State Manager)
module "monitoring" {
  source = "./modules/monitoring"

  prefix            = var.resource_prefix
  region            = var.region
  alert_email       = var.alert_email
  alert_cpu_pct     = var.alert_cpu_pct
  alert_5xx_per_min = var.alert_5xx_per_min
  # by name, not module.cluster.asg_name: monitoring has no graph dependency
  # on the cluster, so it can be applied on its own (-target=module.monitoring)
  asg_name                = "${var.resource_prefix}-k3s-agents"
  alb_arn_suffix          = module.alb.arn_suffix
  target_group_arn_suffix = module.alb.target_group_arn_suffix
}
