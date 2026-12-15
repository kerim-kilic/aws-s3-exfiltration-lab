variable "name" {
  description = "Prefix for the buckets. The other account's IAM policy for the lab can be limited to names that start with it."
  type        = string
  default     = "s3exfil-lab-their"
}

variable "aws_profile" {
  description = "AWS CLI profile for the other account (\"theirs\"). Null uses the environment's credentials."
  type        = string
  default     = null
}

variable "allowed_account_id" {
  description = "The other account. Must not be the lab account. The provider refuses any other."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.allowed_account_id))
    error_message = "Must be a 12-digit AWS account ID."
  }
}

variable "same_region" {
  description = "The lab's Region: their first bucket sits behind the same S3 names as yours."
  type        = string
  default     = "us-east-1"
}

variable "other_region" {
  description = "A second Region, outside the reach of the lab's S3 gateway endpoint."
  type        = string
  default     = "us-west-2"
}
