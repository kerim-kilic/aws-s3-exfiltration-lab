#!/usr/bin/env bash
# After both destroys: confirms nothing billable or reachable is left, in either account. Prints counts only.
# shellcheck source=env.sh
source "$(dirname "$0")/env.sh"

region=$(lab_region)
left=0

count() {
  local label=$1 n=$2
  if [[ -z $n ]]; then
    printf '%-44s %s\n' "$label" "CAN'T CHECK"
    left=1
  elif [[ $n == 0 ]]; then
    printf '%-44s %s\n' "$label" "none"
  else
    printf '%-44s %s\n' "$label" "$n LEFT"
    left=1
  fi
}

count "Lab: Network Firewalls" "$(lab_aws network-firewall list-firewalls --region "$region" \
  --query "length(Firewalls[?starts_with(FirewallName, 's3exfil-lab')])" --output text)"
count "Lab: running or stopped instances" "$(lab_aws ec2 describe-instances --region "$region" \
  --filters "Name=tag:Project,Values=s3exfil-lab" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query 'length(Reservations[].Instances[])' --output text)"
count "Lab: NAT gateways" "$(lab_aws ec2 describe-nat-gateways --region "$region" \
  --filter "Name=state,Values=pending,available,deleting" "Name=tag:Project,Values=s3exfil-lab" \
  --query 'length(NatGateways)' --output text)"
count "Lab: Elastic IPs" "$(lab_aws ec2 describe-addresses --region "$region" \
  --filters "Name=tag:Project,Values=s3exfil-lab" --query 'length(Addresses)' --output text)"
count "Lab: VPCs" "$(lab_aws ec2 describe-vpcs --region "$region" --filters "Name=tag:Project,Values=s3exfil-lab" \
  --query 'length(Vpcs)' --output text)"
count "Lab: S3 buckets" "$(lab_aws s3api list-buckets \
  --query "length(Buckets[?starts_with(Name, 's3exfil-lab-')])" --output text)"
count "Lab: presigned URL parameter" "$(lab_aws ssm describe-parameters --region "$region" \
  --parameter-filters "Key=Name,Option=BeginsWith,Values=/s3exfil-lab/" --query 'length(Parameters)' --output text)"
# By name, from the list their-urls.sh saved: the other account's lab user may not be allowed to list all buckets.
# head-bucket answers 404 once a bucket is gone.
their_left=""
if [[ -f $RAW_DIR/their-buckets.txt ]]; then
  their_left=0
  while read -r bucket_region bucket; do
    # Output first, then grep: with pipefail, the CLI's error exit would hide grep's match.
    if answer=$(their_aws s3api head-bucket --region "$bucket_region" --bucket "$bucket" 2>&1 </dev/null); then
      their_left=$((their_left + 1))
    elif ! grep -q 'Not Found' <<<"$answer"; then
      their_left=""
      break
    fi
  done <"$RAW_DIR/their-buckets.txt"
fi
count "Theirs: S3 buckets" "$their_left"

exit $left
