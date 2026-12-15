# Same-Region S3 traffic takes the endpoint's prefix-list route, which is more specific than 0.0.0.0/0, so it no longer
# passes the firewall. Other Regions' S3 names are not in the prefix list and still do.
resource "aws_vpc_endpoint" "s3" {
  count             = var.enable_s3_gateway_endpoint ? 1 : 0
  vpc_id            = aws_vpc.lab.id
  service_name      = "com.amazonaws.${var.aws_region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.workload.id]
  policy            = var.enable_endpoint_policy ? data.aws_iam_policy_document.own_buckets_only.json : data.aws_iam_policy_document.full_access.json

  tags = { Name = "${var.name}-s3" }
}

# The policy a gateway endpoint gets by default. Written out, so turning the restriction off puts it back.
data "aws_iam_policy_document" "full_access" {
  statement {
    sid       = "Default"
    actions   = ["*"]
    resources = ["*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }
  }
}

# Only buckets owned by the lab account. An endpoint policy never grants anything: it limits what any principal,
# with any credentials or none, can reach through the endpoint. A presigned URL from another account carries that
# account's permission, and this is the check that doesn't care.
data "aws_iam_policy_document" "own_buckets_only" {
  # Step 4b. Amazon Linux 2023's repositories are an S3 bucket owned by AWS. Read only, and by its exact name: a
  # wildcard like al2023-repos-* would also match buckets anyone could create.
  dynamic "statement" {
    for_each = var.endpoint_policy_allows_os_repos ? [1] : []
    content {
      sid       = "AmazonLinuxRepositories"
      actions   = ["s3:GetObject"]
      resources = ["arn:aws:s3:::al2023-repos-${var.aws_region}-de612dc2/*"]

      principals {
        type        = "*"
        identifiers = ["*"]
      }
    }
  }

  statement {
    sid       = "OwnAccountBucketsOnly"
    actions   = ["s3:*"]
    resources = ["*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "StringEquals"
      variable = "s3:ResourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}
