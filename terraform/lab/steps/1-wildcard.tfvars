# Step 1: through the firewall, with the allowlist many policies end up with: .amazonaws.com, because "the AWS APIs
# need it". Every S3 bucket in every account is behind a name that matches.
step                   = "1-wildcard"
route_through_firewall = true
allowlist              = "wildcard"
