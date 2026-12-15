# shellcheck shell=bash
# Sourced by the other scripts: shared settings and helpers.
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
LAB_DIR="$REPO_ROOT/terraform/lab"
THEIR_DIR="$REPO_ROOT/terraform/their-side"
# shellcheck disable=SC2034 # read by the scripts that source this file
# One folder per run of all the steps, so a later run never overwrites an earlier one: LAB_RUN=run-2 scripts/...
# The default isn't one of the published runs (run-1 to run-3), so scrub.py never overwrites those.
RAW_DIR="$REPO_ROOT/captures/raw/${LAB_RUN:-my-run}"

# Two accounts, two profiles, always named on the command line: no script relies on AWS_PROFILE, so a call can't land
# in the wrong account. The Terraform roots read the same names from their terraform.tfvars.
tfvar() {
  sed -n "s/^$2 *= *\"\(.*\)\".*/\1/p" "$1/terraform.tfvars" 2>/dev/null || true
}
LAB_PROFILE=${LAB_PROFILE:-$(tfvar "$LAB_DIR" aws_profile)}
LAB_PROFILE=${LAB_PROFILE:-default}
THEIR_PROFILE=${THEIR_PROFILE:-$(tfvar "$THEIR_DIR" aws_profile)}
THEIR_PROFILE=${THEIR_PROFILE:-s3exfil-their}
export AWS_PAGER=""

lab_aws() { aws --profile "$LAB_PROFILE" "$@"; }
their_aws() { aws --profile "$THEIR_PROFILE" "$@"; }

lab_out() { terraform -chdir="$LAB_DIR" output -raw "$1"; }
their_out() { terraform -chdir="$THEIR_DIR" output -raw "$1"; }

# From terraform.tfvars, so it works before the first apply and after the destroy.
lab_region() {
  local region
  region=$(tfvar "$LAB_DIR" aws_region)
  echo "${region:-us-east-1}"
}

log() {
  printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*" >&2
}
