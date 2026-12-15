# Only for step 2b. Resolved IP validation reads what the VPC's Route 53 Resolver answered through a DNS Firewall rule
# group associated with the VPC. The group has no rules: it blocks no lookups, it only has to be there.
resource "aws_route53_resolver_firewall_rule_group" "lab" {
  count = var.enable_resolved_ip_validation ? 1 : 0
  name  = var.name
}

resource "aws_route53_resolver_firewall_rule_group_association" "lab" {
  count                  = var.enable_resolved_ip_validation ? 1 : 0
  name                   = var.name
  firewall_rule_group_id = aws_route53_resolver_firewall_rule_group.lab[0].id
  vpc_id                 = aws_vpc.lab.id
  priority               = 101
  mutation_protection    = "DISABLED"
}
