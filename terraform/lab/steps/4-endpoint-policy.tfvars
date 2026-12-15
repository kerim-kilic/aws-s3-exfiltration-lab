# Step 4: as step 3, with an endpoint policy that only allows buckets owned by the lab account (s3:ResourceAccount).
# The endpoint sees which bucket a request is for, whatever name the TLS handshake carried.
step                       = "4-endpoint-policy"
route_through_firewall     = true
allowlist                  = "exact"
enable_s3_gateway_endpoint = true
enable_endpoint_policy     = true
