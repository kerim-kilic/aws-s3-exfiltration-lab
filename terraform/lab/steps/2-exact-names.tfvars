# Step 2: the allowlist names your bucket exactly, plus Systems Manager. The plain upload to their bucket should be
# dropped. The forged-SNI and path-style attempts, which run in every step, show whether that is the end of it.
step                   = "2-exact-names"
route_through_firewall = true
allowlist              = "exact"
