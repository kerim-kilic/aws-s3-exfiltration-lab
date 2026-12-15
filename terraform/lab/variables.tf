variable "name" {
  description = "Prefix for everything the lab creates."
  type        = string
  default     = "s3exfil-lab"
}

variable "aws_region" {
  description = "Region for the lab. The S3 gateway endpoint and the firewall allowlist are built for this Region."
  type        = string
  default     = "us-east-1"
}

variable "aws_profile" {
  description = "AWS CLI profile for the lab account. Null uses the environment's credentials."
  type        = string
  default     = null
}

variable "allowed_account_id" {
  description = "The lab account (\"yours\"). The provider refuses any other."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.allowed_account_id))
    error_message = "Must be a 12-digit AWS account ID."
  }
}

variable "vpc_cidr" {
  description = "IPv4 range for the VPC. IPv4 only: IPv6 is a different lab."
  type        = string
  default     = "10.40.0.0/24"
}

variable "instance_type" {
  description = "Instance type for the workload instance."
  type        = string
  default     = "t3.micro"
}

variable "check_interval" {
  description = "How often the instance runs its upload attempts, as a systemd time span."
  type        = string
  default     = "3min"
}

variable "their_urls_parameter" {
  description = "SSM parameter (SecureString) that holds the presigned PUT URLs for the other account's buckets. Written by scripts/their-urls.sh, never by Terraform, so the URLs never reach the state."
  type        = string
  default     = "/s3exfil-lab/their-urls"
}

# Set per step, see steps/.

variable "step" {
  description = "Lab step. Tagged on the instance, which reads it from instance metadata and files its results under it."
  type        = string
  default     = "0-baseline"
}

variable "route_through_firewall" {
  description = "Send the workload subnet's internet traffic through the Network Firewall endpoint. Off: straight to the NAT gateway (step 0)."
  type        = bool
  default     = false
}

variable "allowlist" {
  description = "Which names the firewall lets through: \"wildcard\" (.amazonaws.com) or \"exact\" (your bucket and the Systems Manager endpoints)."
  type        = string
  default     = "exact"

  validation {
    condition     = contains(["wildcard", "exact"], var.allowlist)
    error_message = "Must be \"wildcard\" or \"exact\"."
  }
}

variable "enable_resolved_ip_validation" {
  description = "Resolved IP validation on the firewall policy (drop connections to addresses the VPC's Route 53 Resolver didn't return), and AWS_ROUTE_53_RESOLVED_DOMAIN on the allowlist, so an allowed name must also have resolved to the address the connection goes to (step 2b)."
  type        = bool
  default     = false
}

variable "enable_s3_gateway_endpoint" {
  description = "Add an S3 gateway endpoint to the workload subnet's route table: same-Region S3 traffic then goes around the firewall."
  type        = bool
  default     = false
}

variable "endpoint_policy_allows_os_repos" {
  description = "Also let the endpoint policy read Amazon Linux's package repository bucket, by its exact name (step 4b). Without it, dnf fails behind the policy, and with its default skip_if_unavailable says nothing."
  type        = bool
  default     = false
}

variable "enable_endpoint_policy" {
  description = "Limit the S3 gateway endpoint to buckets owned by the lab account (s3:ResourceAccount). Off: the default full-access policy."
  type        = bool
  default     = false
}
