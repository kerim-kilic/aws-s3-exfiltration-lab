# Accepted for a short-lived lab (see the README's "Shortcuts taken"): no VPC Flow Logs. The firewall's own flow log
# covers the traffic the lab is about.
#trivy:ignore:AWS-0178
resource "aws_vpc" "lab" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = var.name }
}

resource "aws_internet_gateway" "lab" {
  vpc_id = aws_vpc.lab.id
  tags   = { Name = var.name }
}

# One Availability Zone: the path is the same in every zone, and each firewall endpoint is billed by the hour.
resource "aws_subnet" "workload" {
  vpc_id            = aws_vpc.lab.id
  availability_zone = local.az
  cidr_block        = local.workload_cidr
  tags              = { Name = "${var.name}-workload" }
}

resource "aws_subnet" "firewall" {
  vpc_id            = aws_vpc.lab.id
  availability_zone = local.az
  cidr_block        = local.firewall_cidr
  tags              = { Name = "${var.name}-firewall" }
}

resource "aws_subnet" "public" {
  vpc_id            = aws_vpc.lab.id
  availability_zone = local.az
  cidr_block        = local.public_cidr
  tags              = { Name = "${var.name}-public" }
}

resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "${var.name}-nat" }
}

resource "aws_nat_gateway" "lab" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public.id
  tags          = { Name = var.name }

  depends_on = [aws_internet_gateway.lab]
}

# Routes are separate resources, so a step can add, change or remove one without replacing the table.

# Workload: everything leaves through the firewall endpoint, or in step 0 straight through the NAT gateway.
resource "aws_route_table" "workload" {
  vpc_id = aws_vpc.lab.id
  tags   = { Name = "${var.name}-workload" }
}

resource "aws_route" "workload_default" {
  route_table_id         = aws_route_table.workload.id
  destination_cidr_block = "0.0.0.0/0"
  vpc_endpoint_id        = var.route_through_firewall ? local.firewall_endpoint_id : null
  nat_gateway_id         = var.route_through_firewall ? null : aws_nat_gateway.lab.id
}

resource "aws_route_table_association" "workload" {
  subnet_id      = aws_subnet.workload.id
  route_table_id = aws_route_table.workload.id
}

# Firewall subnet: what the firewall lets through goes on to the NAT gateway.
resource "aws_route_table" "firewall" {
  vpc_id = aws_vpc.lab.id
  tags   = { Name = "${var.name}-firewall" }
}

resource "aws_route" "firewall_default" {
  route_table_id         = aws_route_table.firewall.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.lab.id
}

resource "aws_route_table_association" "firewall" {
  subnet_id      = aws_subnet.firewall.id
  route_table_id = aws_route_table.firewall.id
}

# Public subnet: the NAT gateway's way out, and the return path to the workload through the firewall, so the firewall
# sees both directions of every flow.
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.lab.id
  tags   = { Name = "${var.name}-public" }
}

resource "aws_route" "public_default" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.lab.id
}

resource "aws_route" "public_to_workload" {
  count                  = var.route_through_firewall ? 1 : 0
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = local.workload_cidr
  vpc_endpoint_id        = local.firewall_endpoint_id
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}
