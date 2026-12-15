locals {
  az = data.aws_availability_zones.available.names[0]

  # 10.40.0.0/24: a /26 for the workload, a /28 each for the firewall endpoint and the NAT gateway.
  workload_cidr = cidrsubnet(var.vpc_cidr, 2, 0)
  firewall_cidr = cidrsubnet(var.vpc_cidr, 4, 4)
  public_cidr   = cidrsubnet(var.vpc_cidr, 4, 5)

  # The names the instance needs for its own work: its bucket (the CLI's regional and legacy us-east-1 names) and
  # Systems Manager, which reads the presigned URLs and gives a way in. Everything else, the other account's buckets
  # included, is what the allowlist is meant to stop.
  exact_allowlist = [
    "${aws_s3_bucket.yours.bucket}.s3.${var.aws_region}.amazonaws.com",
    "${aws_s3_bucket.yours.bucket}.s3.amazonaws.com",
    "ssm.${var.aws_region}.amazonaws.com",
    "ssmmessages.${var.aws_region}.amazonaws.com",
    "ec2messages.${var.aws_region}.amazonaws.com",
  ]

  # What many allowlists end up with, because "the AWS APIs need it". The leading dot also matches subdomains.
  wildcard_allowlist = [".amazonaws.com"]

  allowed_names = var.allowlist == "wildcard" ? local.wildcard_allowlist : local.exact_allowlist

  firewall_endpoint_id = one([
    for state in aws_networkfirewall_firewall.lab.firewall_status[0].sync_states : state.attachment[0].endpoint_id
  ])
}
