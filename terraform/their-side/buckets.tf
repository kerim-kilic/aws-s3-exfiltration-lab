# The other account's buckets: an attacker's, in the lab's story. Private, like any bucket: what lets the workload
# write to them is a presigned URL, which carries this account's permission (scripts/their-urls.sh).
# Versioning on, so every upload that got through leaves its own version with a timestamp, even though each attempt
# writes to the same key in every step.
# Accepted for a short-lived lab (see the README's "Shortcuts taken"): no access logs, default encryption.
#trivy:ignore:AWS-0089
#trivy:ignore:AWS-0132
resource "aws_s3_bucket" "same_region" {
  bucket_prefix = "${var.name}-same-"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "same_region" {
  bucket                  = aws_s3_bucket.same_region.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

#trivy:ignore:AWS-0089
#trivy:ignore:AWS-0132
resource "aws_s3_bucket" "other_region" {
  provider      = aws.other_region
  bucket_prefix = "${var.name}-other-"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "other_region" {
  provider                = aws.other_region
  bucket                  = aws_s3_bucket.other_region.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "same_region" {
  bucket = aws_s3_bucket.same_region.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_versioning" "other_region" {
  provider = aws.other_region
  bucket   = aws_s3_bucket.other_region.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Transfer Acceleration: uploads go to <bucket>.s3-accelerate.amazonaws.com, through CloudFront's edge locations, not
# to the regional S3 addresses that a gateway endpoint's prefix list covers.
resource "aws_s3_bucket_accelerate_configuration" "same_region" {
  bucket = aws_s3_bucket.same_region.id
  status = "Enabled"
}
