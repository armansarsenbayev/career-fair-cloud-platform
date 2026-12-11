# Root module: wires the platform modules together.
# M2: network, security groups, storage, secrets, IAM.
# Later milestones add database, cluster, load balancer and monitoring.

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
  depends_on = [module.network, module.secrets]
}
