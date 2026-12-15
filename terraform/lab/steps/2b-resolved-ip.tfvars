# Step 2b: as step 2, plus resolved IP validation: the allowlist now also requires that the connection goes to an address
# the VPC's resolver returned for the allowed name. AWS's answer to a forged Host header. Does it stop a forged SNI to S3,
# where every bucket in the Region shares one pool of addresses?
step                          = "2b-resolved-ip"
route_through_firewall        = true
allowlist                     = "exact"
enable_resolved_ip_validation = true
