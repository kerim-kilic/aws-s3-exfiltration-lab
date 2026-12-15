# Step 4b: step 4's endpoint policy, plus read access to Amazon Linux's package repository bucket by its exact name.
# The policy readers can copy: package updates work again, and the other account's buckets stay out of reach.
step                            = "4b-policy-os-repos"
route_through_firewall          = true
allowlist                       = "exact"
enable_s3_gateway_endpoint      = true
enable_endpoint_policy          = true
endpoint_policy_allows_os_repos = true
