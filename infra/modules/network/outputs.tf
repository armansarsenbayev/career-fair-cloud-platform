output "vpc_id" {
  value = aws_vpc.this.id
}

output "vpc_cidr" {
  value = aws_vpc.this.cidr_block
}

output "subnets" {
  value = {
    for name, s in aws_subnet.this :
    name => { id = s.id, cidr = s.cidr_block, az = s.availability_zone, tier = local.subnets[name].tier }
  }
}

output "subnet_ids_by_tier" {
  value = { for tier, names in local.tier_subnets : tier => [for n in names : aws_subnet.this[n].id] }
}

output "nat_public_ip" {
  value = aws_eip.nat.public_ip
}
