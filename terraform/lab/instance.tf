resource "aws_security_group" "instance" {
  name        = "${var.name}-instance"
  description = "Workload instance: outbound only"
  vpc_id      = aws_vpc.lab.id
  tags        = { Name = "${var.name}-instance" }
}

#trivy:ignore:AWS-0104 Open egress on purpose: the firewall, not the security group, is the control under test.
resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.instance.id
  description       = "All outbound IPv4"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_instance" "workload" {
  ami                    = data.aws_ssm_parameter.al2023.insecure_value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.workload.id
  vpc_security_group_ids = [aws_security_group.instance.id]
  iam_instance_profile   = aws_iam_instance_profile.instance.name

  # User data only runs on an instance's first boot: changed checks need a new instance.
  user_data_replace_on_change = true
  user_data = templatefile("${path.module}/../../instance/user-data.sh.tftpl", {
    checks_gz = base64gzip(file("${path.module}/../../instance/lab-checks.sh"))
    bucket    = aws_s3_bucket.yours.id
    region    = var.aws_region
    parameter = var.their_urls_parameter
    interval  = var.check_interval
  })

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
    # The checks read the LabStep tag from instance metadata, so a new step needs no new instance.
    instance_metadata_tags = "enabled"
  }

  root_block_device {
    volume_type = "gp3"
    encrypted   = true
  }

  tags = {
    Name    = "${var.name}-workload"
    LabStep = var.step
  }

  lifecycle {
    # A new Amazon Linux release mid-session shouldn't replace the instance.
    ignore_changes = [ami]
  }

  depends_on = [aws_route_table_association.workload, aws_route.workload_default, aws_iam_role_policy.instance]
}
