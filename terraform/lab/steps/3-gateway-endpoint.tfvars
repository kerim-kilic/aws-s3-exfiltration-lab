# Step 3: as step 2, plus an S3 gateway endpoint with its default policy, as most VPCs have for cost. Same-Region S3
# traffic now goes around the firewall; their bucket in another Region still goes through it.
step                       = "3-gateway-endpoint"
route_through_firewall     = true
allowlist                  = "exact"
enable_s3_gateway_endpoint = true
