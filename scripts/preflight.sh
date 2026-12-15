#!/usr/bin/env bash
# Checks before the first apply of a session. Prints no account details, only whether they match.
# shellcheck source=env.sh
source "$(dirname "$0")/env.sh"

fail=0
check() { printf '%-52s %s\n' "$1" "$2"; }

for tool in terraform aws python3 curl; do
  if command -v "$tool" >/dev/null; then check "$tool" "ok"; else check "$tool" "MISSING"; fail=1; fi
done

account_of() { aws --profile "$1" sts get-caller-identity --query Account --output text 2>/dev/null; }
wanted_of() { sed -n 's/^allowed_account_id *= *"\([0-9]*\)".*/\1/p' "$1/terraform.tfvars" 2>/dev/null; }

for side in lab their; do
  if [[ $side == lab ]]; then profile=$LAB_PROFILE dir=$LAB_DIR; else profile=$THEIR_PROFILE dir=$THEIR_DIR; fi
  if ! account=$(account_of "$profile"); then
    check "Profile $profile ($side)" "NO CREDENTIALS"
    fail=1
    continue
  fi
  check "Profile $profile ($side)" "ok"
  if [[ ! -f $dir/terraform.tfvars ]]; then
    check "${dir#"$REPO_ROOT"/}/terraform.tfvars" "MISSING (copy terraform.tfvars.example)"
    fail=1
  elif [[ $account == "$(wanted_of "$dir")" ]]; then
    check "  is the account in ${dir#"$REPO_ROOT"/}" "yes"
  else
    check "  is the account in ${dir#"$REPO_ROOT"/}" "NO: stop here"
    fail=1
  fi
  declare "${side}_account=$account"
done

# shellcheck disable=SC2154 # set by declare above
if [[ -n ${lab_account:-} && ${lab_account:-} == "${their_account:-}" ]]; then
  check "The two profiles are different accounts" "NO: step 4 needs two accounts"
  fail=1
fi

region=$(lab_region)
check "Region" "$region"

if [[ -n ${lab_account:-} ]]; then
  if ! budgets=$(lab_aws budgets describe-budgets --account-id "$lab_account" --query 'length(Budgets)' --output text 2>/dev/null); then
    # Some accounts block the Budgets API, for example ones lent out for training; their owner's limits apply instead.
    check "AWS Budgets alert (lab account)" "CAN'T CHECK (Budgets API denied)"
  elif [[ $budgets =~ ^[1-9] ]]; then
    check "AWS Budgets alert (lab account)" "ok ($budgets budget(s))"
  else
    check "AWS Budgets alert (lab account)" "NONE: create one first"
    fail=1
  fi
  check "Network Firewalls already in $region" "$(lab_aws network-firewall list-firewalls --region "$region" \
    --query 'length(Firewalls)' --output text 2>/dev/null || echo "CAN'T LIST")"
  check "Elastic IPs already in $region" "$(lab_aws ec2 describe-addresses --region "$region" \
    --query 'length(Addresses)' --output text)"
fi

exit $fail
