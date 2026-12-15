# Step 5: the endpoint policy from step 4, but with step 1's wildcard allowlist. Is the endpoint policy enough on its
# own? It only sees traffic that goes through the endpoint: other Regions and Transfer Acceleration don't.
step                       = "5-policy-wildcard"
route_through_firewall     = true
allowlist                  = "wildcard"
enable_s3_gateway_endpoint = true
enable_endpoint_policy     = true
