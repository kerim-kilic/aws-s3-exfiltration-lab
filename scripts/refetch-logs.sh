#!/usr/bin/env bash
# Run once after the last step, before the destroy: firewall log lines reach CloudWatch several minutes after the
# traffic, often later than collect.sh waits. For each step of the current run, fetches the alert and flow log lines
# again for the step's window (window.txt, written by collect.sh: from the start of its collect to its end, which is at least 90 seconds after
# the last check run), and overwrites the step's firewall/*-log.json.
# shellcheck source=env.sh
source "$(dirname "$0")/env.sh"

region=$(lab_out aws_region)
for dir in "$RAW_DIR"/*/; do
  step=$(basename "$dir")
  if [[ ! -f $dir/window.txt ]]; then
    log "$step: no window.txt, skipped"
    continue
  fi
  start=$(sed -n 's/^start_ms=//p' "$dir/window.txt")
  end=$(sed -n 's/^end_ms=//p' "$dir/window.txt")
  for kind in alert flow; do
    lab_aws logs filter-log-events --region "$region" --log-group-name "$(lab_out "${kind}_log_group")" \
      --start-time "$start" --end-time "$end" --query 'events[].message' --output json >"$dir/firewall/$kind-log.json"
  done
  log "$step: $(python3 -I -c 'import json, sys; print(len(json.load(open(sys.argv[1]))))' "$dir/firewall/alert-log.json") alert lines"
done
