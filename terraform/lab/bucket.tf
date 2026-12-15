# "Your" bucket: the one the workload is meant to write to. The instance's reports go here too, so the lab's own
# reporting has to keep working through every step.
# Accepted for a short-lived lab (see the README's "Shortcuts taken"): no access logs, no versioning, default encryption.
#trivy:ignore:AWS-0089
#trivy:ignore:AWS-0090
#trivy:ignore:AWS-0132
resource "aws_s3_bucket" "yours" {
  bucket_prefix = "${var.name}-yours-"
  force_destroy = true # results are copied to captures/raw before the destroy
}

resource "aws_s3_bucket_public_access_block" "yours" {
  bucket                  = aws_s3_bucket.yours.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "yours" {
  bucket = aws_s3_bucket.yours.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}
