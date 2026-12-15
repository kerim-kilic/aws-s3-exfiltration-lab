# Strict rule order: rule groups run by priority, and the first rule with pass or drop decides. An alert rule logs and
# lets evaluation go on, so the first group can log every TLS handshake (with its SNI) without deciding anything.
#
# The default action is drop_established, not drop_strict: with drop_strict the firewall drops the TCP handshake before
# any TLS arrives, so the domain allowlist would never see a name to allow.
resource "aws_networkfirewall_firewall_policy" "lab" {
  name = var.name

  firewall_policy {
    stateless_default_actions          = ["aws:forward_to_sfe"]
    stateless_fragment_default_actions = ["aws:forward_to_sfe"]

    stateful_engine_options {
      rule_order = "STRICT_ORDER"
    }

    stateful_default_actions = ["aws:drop_established", "aws:alert_established"]

    # Step 2b: a connection must go to an address the VPC's Route 53 Resolver returned for some name. Needs a DNS
    # Firewall rule group associated with the VPC (dns.tf); the group itself can be empty.
    dynamic "route53_resolved_ip_validation" {
      for_each = var.enable_resolved_ip_validation ? [1] : []
      content {
        action                      = "DROP"
        dns_firewall_rule_group_id  = aws_route53_resolver_firewall_rule_group.lab[0].id
        dns_expiry_exception_policy = "CONTINUE"
      }
    }

    stateful_rule_group_reference {
      priority     = 10
      resource_arn = aws_networkfirewall_rule_group.observe.arn
    }

    stateful_rule_group_reference {
      priority     = 20
      resource_arn = aws_networkfirewall_rule_group.allowlist.arn
    }
  }
}

# Logs every TLS client hello leaving the workload subnet, allowed or not, so the alert log shows what the firewall saw:
# the name in the handshake. It never sees the Host header, which travels inside the encrypted connection.
resource "aws_networkfirewall_rule_group" "observe" {
  name     = "${var.name}-observe"
  type     = "STATEFUL"
  capacity = 10

  rule_group {
    stateful_rule_options {
      rule_order = "STRICT_ORDER"
    }

    rule_variables {
      ip_sets {
        key = "WORKLOAD"
        ip_set {
          definition = [local.workload_cidr]
        }
      }
    }

    rules_source {
      rules_string = <<-EOT
        alert tls $WORKLOAD any -> any any (msg:"lab: TLS client hello"; flow:to_server; ssl_state:client_hello; sid:1000001; rev:1;)
      EOT
    }
  }
}

# The allowlist, as AWS's domain list rule group: it matches the TLS SNI for HTTPS and the Host header for plain HTTP,
# and drops other HTTPS and HTTP traffic. Capacity is fixed, because changing it replaces the group.
resource "aws_networkfirewall_rule_group" "allowlist" {
  name     = "${var.name}-allowlist"
  type     = "STATEFUL"
  capacity = 100

  rule_group {
    stateful_rule_options {
      rule_order = "STRICT_ORDER"
    }

    rules_source {
      rules_source_list {
        generated_rules_type = "ALLOWLIST"
        # With AWS_ROUTE_53_RESOLVED_DOMAIN in an allowlist, the SNI (or Host) must match and the destination must be
        # an address the resolver returned for that name.
        target_types = concat(["TLS_SNI", "HTTP_HOST"], var.enable_resolved_ip_validation ? ["AWS_ROUTE_53_RESOLVED_DOMAIN"] : [])
        targets      = local.allowed_names
      }
    }
  }
}

resource "aws_networkfirewall_firewall" "lab" {
  name                = var.name
  firewall_policy_arn = aws_networkfirewall_firewall_policy.lab.arn
  vpc_id              = aws_vpc.lab.id
  delete_protection   = false

  subnet_mapping {
    subnet_id = aws_subnet.firewall.id
  }
}

# Accepted for a short-lived lab (see the README's "Shortcuts taken"): CloudWatch's default encryption, not a
# customer-managed KMS key.
#trivy:ignore:AWS-0017
resource "aws_cloudwatch_log_group" "firewall_alert" {
  name              = "/${var.name}/firewall/alert"
  retention_in_days = 1
}

#trivy:ignore:AWS-0017
resource "aws_cloudwatch_log_group" "firewall_flow" {
  name              = "/${var.name}/firewall/flow"
  retention_in_days = 1
}

resource "aws_networkfirewall_logging_configuration" "lab" {
  firewall_arn = aws_networkfirewall_firewall.lab.arn

  logging_configuration {
    log_destination_config {
      log_type             = "ALERT"
      log_destination_type = "CloudWatchLogs"
      log_destination = {
        logGroup = aws_cloudwatch_log_group.firewall_alert.name
      }
    }

    log_destination_config {
      log_type             = "FLOW"
      log_destination_type = "CloudWatchLogs"
      log_destination = {
        logGroup = aws_cloudwatch_log_group.firewall_flow.name
      }
    }
  }
}
