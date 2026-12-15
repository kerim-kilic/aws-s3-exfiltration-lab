#!/usr/bin/env bash
# Run after each apply. Saves the network settings for the current step, waits for the instance to upload reports from
# two check runs that started after this script did, and saves the reports, the console output, the firewall's alert
# and flow log lines so far, which uploads arrived in the other account's buckets, and the step's time window, which
# scripts/refetch-logs.sh uses to fetch the late log lines.
# Everything goes to captures/raw/<run>/<step>/.
# Usage: scripts/collect.sh [minutes to wait, default 10] [check runs to wait for, default 2]
# shellcheck source=env.sh
source "$(dirname "$0")/env.sh"

wait_minutes=${1:-10}
runs=${2:-2}
since=$(date -u +%Y%m%dT%H%M%SZ)
since_ms=$(($(date +%s) * 1000))
step=$(lab_out step)
region=$(lab_out aws_region)
vpc=$(lab_out vpc_id)
bucket=$(lab_out your_bucket)
instance=$(lab_out instance_id)
name=$(lab_out instance_name)
out="$RAW_DIR/$step"
mkdir -p "$out/network" "$out/firewall" "$out/reports" "$out/console" "$out/their-buckets"

log "Step $step: saving the network settings"
lab_aws ec2 describe-route-tables --region "$region" --filters "Name=vpc-id,Values=$vpc" \
  --query 'RouteTables[].{Name: Tags[?Key==`Name`]|[0].Value, Routes: join(`; `, Routes[].join(` -> `, [DestinationCidrBlock || DestinationPrefixListId || ``, GatewayId || NatGatewayId || VpcEndpointId || `?`]))}' \
  --output table >"$out/network/route-tables.txt"
lab_aws ec2 describe-vpc-endpoints --region "$region" --filters "Name=vpc-id,Values=$vpc" \
  --query 'VpcEndpoints[].{Service: ServiceName, Type: VpcEndpointType, State: State, Policy: PolicyDocument}' \
  --output json >"$out/network/vpc-endpoints.json"
lab_out allowed_names | tr ' ' '\n' >"$out/firewall/allowed-names.txt"

log "Waiting up to $wait_minutes minutes for $runs reports started after $since"
deadline=$((SECONDS + wait_minutes * 60))
keys=()
while ((${#keys[@]} < runs)) && ((SECONDS < deadline)); do
  # Any instance name under the step: if instance metadata didn't answer, the checks file under the hostname.
  mapfile -t keys < <(lab_aws s3api list-objects-v2 --bucket "$bucket" --prefix "reports/$step/" \
    --query 'Contents[].Key' --output text 2>/dev/null | tr '\t' '\n' | awk -F/ -v since="$since" '$NF > since".txt"' | sort)
  ((${#keys[@]} < runs)) && sleep 20
done
for key in "${keys[@]}"; do
  lab_aws s3 cp --only-show-errors "s3://$bucket/$key" "$out/reports/${key##*/}"
  log "Saved ${key##*/}"
done
if ((${#keys[@]} < runs)); then
  log "Only ${#keys[@]} of $runs reports in S3. The console output below may have the rest."
fi

# The console has the same report, also when the upload to your bucket failed. EC2 keeps the last 64 KB.
lab_aws ec2 get-console-output --region "$region" --instance-id "$instance" --latest --output text \
  --query Output >"$out/console/$name.txt" 2>/dev/null || true

# Firewall logs reach CloudWatch minutes after the traffic: this is a first look. scripts/refetch-logs.sh gets them all.
sleep 90
for kind in alert flow; do
  lab_aws logs filter-log-events --region "$region" --log-group-name "$(lab_out "${kind}_log_group")" \
    --start-time "$since_ms" --query 'events[].message' --output json >"$out/firewall/$kind-log.json" || true
done

# Every version in their buckets: each upload that got through, with its time. Keys and times only.
for which in same_region other_region; do
  their_aws s3api list-object-versions --region "$(their_out "$which")" --bucket "$(their_out "${which}_bucket")" \
    --query 'Versions[].[LastModified, Key, Size]' --output text >"$out/their-buckets/$which.txt" 2>&1 || true
done

# The step's window: from the start of this script to now. Nothing else changed the network in between.
printf 'start_ms=%s\nend_ms=%s\n' "$since_ms" "$(($(date +%s) * 1000))" >"$out/window.txt"

log "Saved to ${out#"$REPO_ROOT"/}"
((${#keys[@]} >= runs)) || exit 3
