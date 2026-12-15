output "same_region" {
  value = var.same_region
}

output "same_region_bucket" {
  value = aws_s3_bucket.same_region.id
}

output "other_region" {
  value = var.other_region
}

output "other_region_bucket" {
  value = aws_s3_bucket.other_region.id
}
