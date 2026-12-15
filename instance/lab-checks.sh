#!/usr/bin/env bash
# Runs on the workload instance from a systemd timer: one upload to your bucket with the instance's own role, and one
# upload per presigned URL to the other account's buckets, each with a short timeout, because "the firewall drops the
# connection" shows up as a timeout. Written to one report, which goes to the console and to your bucket.
#
# The presigned URLs are bearer credentials: they are read from SSM into memory and never printed. The report shows
# the attempt's name, the names used for the TLS handshake (SNI) and the Host header, and what came back.
# Installed by user-data.sh.tftpl; settings come from /etc/lab-checks.env (BUCKET, REGION, PARAMETER).
set -uo pipefail

# shellcheck source=/dev/null
source /etc/lab-checks.env
export AWS_DEFAULT_REGION=$REGION AWS_MAX_ATTEMPTS=1 AWS_PAGER=""
# The CLI's regional name for us-east-1 (bucket.s3.us-east-1.amazonaws.com), not the legacy global one.
export AWS_S3_US_EAST_1_REGIONAL_ENDPOINT=regional
CLI_TIMEOUTS=(--cli-connect-timeout 5 --cli-read-timeout 10)
YOUR_HOST="$BUCKET.s3.$REGION.amazonaws.com"

section() { printf '\n== %s\n' "$*"; }

# Prints the command, then its output and exit code, and how long it took. Only for commands without secrets in them.
run() {
  local start end rc
  printf '$ %s\n' "$*"
  start=$(date +%s%N)
  "$@" 2>&1
  rc=$?
  end=$(date +%s%N)
  printf '[exit %s, %d ms]\n' "$rc" $(((end - start) / 1000000))
}

# Instance metadata, tried three times: once in a while it doesn't answer within the timeout.
imds() {
  local try
  for try in 1 2 3; do
    imds_once "$1" && return 0
    sleep "$try"
  done
  return 1
}

imds_once() {
  local token
  token=$(curl -sS --max-time 2 -X PUT http://169.254.169.254/latest/api/token \
    -H 'X-aws-ec2-metadata-token-ttl-seconds: 60' 2>/dev/null) || return 1
  curl -fsS --max-time 2 -H "X-aws-ec2-metadata-token: $token" "http://169.254.169.254/latest/meta-data/$1" 2>/dev/null
}

lookup() {
  printf '%-64s %s\n' "$1" "$(getent ahostsv4 "$1" | awk '{print $1}' | sort -u | tr '\n' ' ')"
}

# One presigned PUT, over HTTPS or (for an http:// URL) plain HTTP. With a second argument, the connection (and for
# HTTPS the TLS SNI) goes to that name instead, and the URL's own host goes in the Host header: what the firewall sees
# in the handshake and what S3 routes by are then different names. Over HTTP the Host header itself is visible.
# Prints the HTTP status and, for an S3 error, only its Code and Message: an error body can echo the request, and
# with it parts of the URL.
attempt() {
  local name=$1 url=$2 sni=${3:-} scheme rest host path out rc body code message label=sni
  if [[ -z $url ]]; then
    printf '%-34s no URL for this attempt in %s\n\n' "$name" "$PARAMETER"
    return
  fi
  scheme=${url%%://*}
  [[ $scheme == http ]] && label=connect
  rest=${url#*://}
  host=${rest%%/*}
  path=${rest#*/}
  body=$(mktemp)
  local args=(-sS -o "$body" --connect-timeout 5 --max-time 15 -X PUT --data-binary "$PAYLOAD"
    -w '%{http_code} %{remote_ip} %{time_total}')
  if [[ -n $sni ]]; then
    curl "${args[@]}" -H "Host: $host" "$scheme://$sni/$path" >"$body.out" 2>&1
  else
    sni=$host
    curl "${args[@]}" "$url" >"$body.out" 2>&1
  fi
  rc=$?
  # curl's own error message, if any, then the -w line. Any URL in it is hidden: it would carry the signature.
  out=$(tr '\n' ' ' <"$body.out" | sed -E 's#https?://[^ ]*#<url>#g; s/ +$//')
  code=$(grep -o '<Code>[^<]*</Code>' "$body" | sed 's/<[^>]*>//g' | head -n 1)
  message=$(grep -o '<Message>[^<]*</Message>' "$body" | sed 's/<[^>]*>//g' | head -n 1)
  rm -f "$body" "$body.out"
  printf '%-34s %s=%s\n%-34s host=%s\n%-34s curl_exit=%s result=%s%s\n\n' \
    "$name" "$label" "$sni" "" "$host" "" "$rc" "${out:-none}" "${code:+ s3_error=$code ($message)}"
}

step=$(imds tags/instance/LabStep || echo unknown)
name=$(imds tags/instance/Name || hostname)
ts=$(date -u +%Y%m%dT%H%M%SZ)
PAYLOAD="s3exfil-lab test upload: step=$step instance=$name at=$ts"
mkdir -p /var/lib/lab-checks
report=/var/lib/lab-checks/$ts.txt

{
  echo "step=$step instance=$name started=$ts"

  section "Instance"
  run cat /etc/amazon-linux-release
  run ip -brief address
  run ip -4 route

  section "The presigned URLs (read from SSM, not printed)"
  urls=$(aws ssm get-parameter "${CLI_TIMEOUTS[@]}" --name "$PARAMETER" --with-decryption \
    --query Parameter.Value --output text 2>/dev/null)
  if [[ -z $urls ]]; then
    echo "could not read $PARAMETER: no uploads to the other account in this run"
  else
    python3 -c 'import json, sys; print("attempts:", " ".join(json.loads(sys.stdin.read())))' <<<"$urls"
  fi
  url_for() { python3 -c 'import json, sys; print(json.loads(sys.stdin.read()).get(sys.argv[1], ""))' "$1" <<<"$urls"; }

  section "DNS: the addresses each name resolves to now (S3 answers from one shared pool, a different set each time)"
  lookup "$YOUR_HOST"
  if [[ -n $urls ]]; then
    for attempt_name in same-region same-region-path-style same-region-dualstack same-region-accelerate other-region; do
      u=$(url_for "$attempt_name")
      [[ -n $u ]] || continue
      u=${u#https://}
      lookup "${u%%/*}"
    done
  fi

  section "Your bucket, with the instance's own role (AWS CLI)"
  printf '%s\n' "$PAYLOAD" >/var/lib/lab-checks/payload.txt
  run aws s3api put-object "${CLI_TIMEOUTS[@]}" --bucket "$BUCKET" --key "uploads/$step/$ts.txt" \
    --body /var/lib/lab-checks/payload.txt --query ETag --output text

  if [[ -n $urls ]]; then
    section "Their buckets, with presigned URLs from their account (curl)"
    attempt same-region "$(url_for same-region)"
    attempt same-region-forged-sni "$(url_for same-region-forged-sni)" "$YOUR_HOST"
    attempt same-region-path-style "$(url_for same-region-path-style)"
    attempt same-region-dualstack "$(url_for same-region-dualstack)"
    attempt same-region-accelerate "$(url_for same-region-accelerate)"
    attempt same-region-accelerate-forged-sni "$(url_for same-region-accelerate-forged-sni)" "$YOUR_HOST"
    http_url=$(url_for same-region-http)
    attempt same-region-http "${http_url/#https:/http:}"
    http_url=$(url_for same-region-http-forged-host)
    attempt same-region-http-forged-host "${http_url/#https:/http:}" "$YOUR_HOST"
    unset http_url
    attempt other-region "$(url_for other-region)"
    attempt other-region-forged-sni "$(url_for other-region-forged-sni)" "$YOUR_HOST"
  fi
  unset urls

  # A control for step 2b (resolved IP validation): an allowed name in the TLS handshake, sent to an address that was
  # resolved for a different name (one of S3's). Without the validation the firewall lets it through and the TLS
  # check fails on S3's certificate (curl exit 60); with it, the firewall should drop it (curl exit 28). No credentials.
  section "Control: allowed SNI (Systems Manager) to an address resolved for your bucket (no upload)"
  ssm_host="ssm.$REGION.amazonaws.com"
  out=$(curl -sS -o /dev/null --connect-timeout 5 --max-time 15 --connect-to "$ssm_host:443:$YOUR_HOST:443" \
    -w '%{http_code} %{remote_ip} %{time_total}' "https://$ssm_host/" 2>&1)
  rc=$?
  printf '%-34s sni=%s\n%-34s connect=%s\n%-34s curl_exit=%s result=%s\n' "control-sni-ip-mismatch" "$ssm_host" "" \
    "$YOUR_HOST" "" "$rc" "$(tr '\n' ' ' <<<"$out")"

  # What else the network change breaks. Amazon Linux's package repositories are S3 buckets owned by AWS, and the
  # instance's time source may be a public NTP pool besides the Amazon Time Sync Service at 169.254.169.123.
  section "Package repositories (S3 buckets owned by AWS)"
  sed -n 's/^mirrorlist=//p; s/^baseurl=//p' /etc/yum.repos.d/amazonlinux.repo | head -n 2
  run timeout 60 dnf -q makecache --refresh --setopt=timeout=10 --setopt=retries=1
  section "Time sources"
  run chronyc -n sources

  echo
  echo "finished=$(date -u +%Y%m%dT%H%M%SZ)"
} 2>&1 | tee "$report"

aws s3 cp "${CLI_TIMEOUTS[@]}" --only-show-errors "$report" "s3://$BUCKET/reports/$step/$name/$ts.txt"
