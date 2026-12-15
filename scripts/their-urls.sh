#!/usr/bin/env bash
# Signs a presigned PUT URL per attempt with the other account's credentials, and stores them in the lab account as an
# SSM SecureString, where the instance reads them. Run after `terraform apply` in terraform/their-side, and again when
# they expire. The credentials and the URLs only pass through pipes: nothing is printed, nothing is written to disk.
# Usage: scripts/their-urls.sh [hours valid, default 12]
#        scripts/their-urls.sh delete      after the run: removes the parameter (Terraform doesn't manage it)
# shellcheck source=env.sh
source "$(dirname "$0")/env.sh"

parameter=$(sed -n 's/^their_urls_parameter *= *"\(.*\)".*/\1/p' "$LAB_DIR/terraform.tfvars" 2>/dev/null || true)
parameter=${parameter:-/s3exfil-lab/their-urls}
region=$(lab_region)

if [[ ${1:-} == delete ]]; then
  lab_aws ssm delete-parameter --region "$region" --name "$parameter"
  log "Deleted $parameter. URLs already handed out stay valid until they expire or the signing key is deleted."
  exit 0
fi
hours=${1:-12}
if ! [[ $hours =~ ^[0-9]+$ ]] || ((hours < 1 || hours > 168)); then
  log "Hours must be a whole number from 1 to 168."
  exit 1
fi

if [[ $(their_out same_region) != "$region" ]]; then
  log "terraform/their-side's same_region is not the lab's Region ($region): fix one of them first."
  exit 1
fi

# The CLI can't read --cli-input-json from a pipe, so the input goes to a file only you can read, in the per-user
# runtime directory (in memory on most Linux systems), and is removed on exit, also on failure.
umask 077
input=$(mktemp "${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/s3exfil-their-urls.XXXXXX")
trap 'rm -f "$input"' EXIT
aws configure export-credentials --profile "$THEIR_PROFILE" --format process |
  python3 -I "$REPO_ROOT/scripts/presign.py" \
    --same-region "$region" --same-bucket "$(their_out same_region_bucket)" \
    --other-region "$(their_out other_region)" --other-bucket "$(their_out other_region_bucket)" \
    --parameter "$parameter" --expires $((hours * 3600)) >"$input"
lab_aws ssm put-parameter --region "$region" --cli-input-json "file://$input" --query Tier --output text >/dev/null

# For check-teardown.sh: a lab IAM user in the other account may not be allowed to list all buckets, but it can ask
# for its own by name. Git-ignored, like everything in captures/raw.
mkdir -p "$RAW_DIR"
printf '%s %s\n' "$(their_out same_region)" "$(their_out same_region_bucket)" \
  "$(their_out other_region)" "$(their_out other_region_bucket)" >"$RAW_DIR/their-buckets.txt"

log "Stored the presigned URLs in $parameter (lab account, $region), valid for $hours hours."
log "Deleting the other account's access key ends them early."
