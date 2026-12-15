output "aws_region" {
  value = var.aws_region
}

output "step" {
  value = var.step
}

output "vpc_id" {
  value = aws_vpc.lab.id
}

output "your_bucket" {
  value = aws_s3_bucket.yours.id
}

output "instance_id" {
  value = aws_instance.workload.id
}

output "instance_name" {
  value = aws_instance.workload.tags.Name
}

output "firewall_name" {
  value = aws_networkfirewall_firewall.lab.name
}

output "allowed_names" {
  value = join(" ", local.allowed_names)
}

output "alert_log_group" {
  value = aws_cloudwatch_log_group.firewall_alert.name
}

output "flow_log_group" {
  value = aws_cloudwatch_log_group.firewall_flow.name
}

output "their_urls_parameter" {
  value = var.their_urls_parameter
}
