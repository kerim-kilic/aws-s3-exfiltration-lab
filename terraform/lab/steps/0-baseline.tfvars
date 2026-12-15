# Step 0: no firewall in the path. The workload subnet goes straight to the NAT gateway. Every upload should work: the
# baseline the other steps are measured against. The firewall already exists, so step 1 only changes routes.
step                   = "0-baseline"
route_through_firewall = false
