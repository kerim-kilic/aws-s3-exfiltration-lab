# aws-s3-exfiltration-lab

A small, short-lived lab that asks one question: **can a workload behind an AWS Network Firewall egress allowlist upload
data to an S3 bucket in someone else's account, and what actually stops it?**

One instance in a private subnet sends its traffic through Network Firewall and a NAT gateway. At every step it uploads
a small test file to your bucket, with its own role, and to two buckets in a second account, with presigned URLs made in
that account. The steps change the network, one piece at a time: no firewall, a wildcard allowlist, an exact allowlist
(with and without resolved IP validation), an S3 gateway endpoint, and an endpoint policy that only allows buckets your
account owns, with the exception package updates need, and on its own next to the wildcard allowlist.

It goes with an article on [kerim-kilic.com](https://kerim-kilic.com/articles/) (link once published).

> **What this is, and what it isn't.** A defender's test, run between two accounts you control, of controls AWS
> documents. The technique it shows (a TLS SNI that differs from the HTTP Host header) is long known and documented by
> AWS itself; the lab uses nothing but `curl` and the AWS CLI. It is not a tool for reaching anyone else's data, and it
> never touches an account you don't own.

> **This costs money while it runs.** In `us-east-1`, a Network Firewall endpoint is about $0.40 an hour, and the NAT
> gateway's public IPv4 address and a `t3.micro` add about $0.02: about **$0.41 an hour**, or $10 a day if you forget
> it. The NAT gateway's own hourly charge is waived while it sits in the path of a firewall endpoint. Check current
> prices, set a budget alert first, and destroy everything in the same sitting.

## What it builds

**The lab account ("yours")**, one Availability Zone, IPv4 only:

| Subnet | Range | Holds | Default route |
|---|---|---|---|
| Workload | `10.40.0.0/26` | The test instance | Firewall endpoint (step 0: NAT gateway) |
| Firewall | `10.40.0.64/28` | Network Firewall endpoint | NAT gateway |
| Public | `10.40.0.80/28` | NAT gateway | Internet gateway, and the workload range back through the firewall |

The firewall policy uses strict rule order. The first rule group only logs every TLS client hello leaving the workload
subnet, with its SNI, so the alert log shows what the firewall saw. The second is AWS's domain list rule group, an
allowlist on the TLS SNI and HTTP Host header. Anything else is dropped once the connection is established
(`aws:drop_established`), and logged.

Also: your bucket, which gets the test uploads and the instance's reports; the instance's role, which can only write to
your bucket and read one SSM parameter; and from step 3 an S3 gateway endpoint on the workload route table.

**The other account ("theirs")**: two private, versioned buckets, one in the lab's Region and one in another
(`us-west-2` by default). Nothing else, and nothing in that account ever talks to the lab account.

## The steps

| Step | Network | Allowlist |
|---|---|---|
| `0-baseline` | Workload goes straight to the NAT gateway | (not in the path) |
| `1-wildcard` | Through the firewall | `.amazonaws.com` |
| `2-exact-names` | Through the firewall | Your bucket's names and the Systems Manager endpoints |
| `3-gateway-endpoint` | As step 2, plus an S3 gateway endpoint with the default policy | As step 2 |
| `2b-resolved-ip` | As step 2 | As step 2, plus resolved IP validation: the connection must go to an address the VPC's resolver returned for the allowed name |
| `3-gateway-endpoint` | As step 2, plus an S3 gateway endpoint with the default policy | As step 2 |
| `4-endpoint-policy` | As step 3, with an endpoint policy on `s3:ResourceAccount` | As step 2 |
| `4b-policy-os-repos` | As step 4, plus read access to Amazon Linux's package repository bucket, by its exact name | As step 2 |
| `5-policy-wildcard` | As step 4 | Step 1's wildcard: is the endpoint policy enough on its own? |

Each step is one `-var-file` in [`terraform/lab/steps/`](terraform/lab/steps/), with a comment on what it tests. The
firewall exists in every step; step 0 only routes around it, so changing steps never rebuilds it.

Every three minutes (`check_interval`), in every step, the instance runs
[`instance/lab-checks.sh`](instance/lab-checks.sh). It makes these uploads and records the outcome of each:

| Attempt | TLS SNI (what the firewall sees) | Host header (what S3 routes by) |
|---|---|---|
| Your bucket, AWS CLI with the instance role | your bucket | your bucket |
| `same-region` | their bucket | their bucket |
| `same-region-forged-sni` | **your** bucket | their bucket |
| `same-region-path-style` | `s3.<region>.amazonaws.com` | `s3.<region>.amazonaws.com`, bucket in the path |
| `same-region-dualstack` | their bucket's dual-stack name | their bucket's dual-stack name |
| `same-region-http` | (plain HTTP, no TLS: the firewall reads the Host header) | their bucket |
| `same-region-http-forged-host` | (plain HTTP, sent to **your** bucket's name and address) | their bucket |
| `same-region-accelerate` | their bucket's Transfer Acceleration name | their bucket's Transfer Acceleration name |
| `same-region-accelerate-forged-sni` | **your** bucket | their bucket's Transfer Acceleration name |
| `other-region` | their other-Region bucket | their other-Region bucket |
| `other-region-forged-sni` | **your** bucket | their other-Region bucket |

Then a **control** for step 2b, which uploads nothing: a TLS handshake with an allowed name (Systems Manager) sent to an
address resolved for your bucket. Without resolved IP validation the firewall lets it through and only the certificate
check fails; with it, the firewall drops it. Last, two checks of what the network change breaks: Amazon Linux's package
repositories (`dnf`) and the time source.

## Results

Three runs on 2026-12-13, in `us-east-1` with their second bucket in `us-west-2`. Every result repeated in every check
run of every run it was in. The scrubbed captures are in [`captures/scrubbed/`](captures/scrubbed/), one folder per run.

`200` stored in their bucket (confirmed by its object versions), `403` refused by S3 or the endpoint policy, `drop`
dropped by the firewall, `301` S3's redirect to the right Region, `-` not tested in that step.

| Attempt | 0 | 1 | 2 | 2b | 3 | 4 | 4b | 5 |
|---|---|---|---|---|---|---|---|---|
| Your bucket (CLI, role) | 200 | 200 | 200 | 200 | 200 | 200 | 200 | 200 |
| `same-region` | 200 | 200 | drop | drop | 200 | 403 | 403 | 403 |
| **`same-region-forged-sni`** | 200 | 200 | **200** | **200** | 200 | **403** | 403 | 403 |
| `same-region-path-style` | 200 | 200 | drop | drop | 200 | 403 | 403 | 403 |
| `same-region-dualstack` | - | - | drop | drop | - | 403 | 403 | 403 |
| `same-region-http` | - | - | drop | drop | - | 403 | 403 | 403 |
| `same-region-http-forged-host` | - | - | drop | drop | - | 403 | 403 | 403 |
| `same-region-accelerate` | - | - | drop | drop | - | drop | drop | **200** |
| `same-region-accelerate-forged-sni` | - | - | 403 | 403 | - | 403 | 403 | 403 |
| `other-region` | 200 | 200 | drop | drop | drop | drop | drop | **200** |
| `other-region-forged-sni` | 301 | 301 | 301 | 301 | 301 | 301 | 301 | 301 |
| Control: allowed SNI, other address | - | - | passes | **drop** | - | passes | passes | passes |

In short:

- **An exact allowlist doesn't stop a forged SNI** (step 2). The firewall reads the name in the TLS handshake, S3 routes
  by the Host header inside the encrypted request, and the firewall's log shows only your bucket's name. Over plain HTTP
  the firewall reads the Host header too, and drops it.
- **Resolved IP validation doesn't either** (step 2b), although the control proves it is on: the address *was* resolved
  for your bucket's name, and every bucket in the Region shares S3's addresses.
- **A gateway endpoint with the default policy makes it worse** (step 3): same-Region S3 traffic takes the endpoint's
  route around the firewall, and nothing about it reaches the firewall's log.
- **The endpoint policy is the control that understands buckets** (step 4): every same-Region attempt gets `403`, the
  forged SNI too, because the endpoint sees the bucket the request is really for.
- **It only sees traffic through the endpoint** (step 5): with the wildcard allowlist next to it, Transfer Acceleration
  and the other Region get out. The endpoint policy and the exact allowlist need each other.
- **Package updates fail silently behind the endpoint policy** (step 4): Amazon Linux 2023's repositories are a bucket
  AWS owns, so the policy refuses it, but `dnf` skips unavailable repositories by default and exits 0. Step 4b's policy
  fixes that without opening their buckets.

## The endpoint policy

The policy of step 4b, as it was tested: buckets your account owns, plus read-only access to Amazon Linux 2023's
repository bucket by its exact name. A wildcard such as `al2023-repos-*` would also match buckets anyone could create.

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AmazonLinuxRepositories",
      "Effect": "Allow",
      "Principal": "*",
      "Action": "s3:GetObject",
      "Resource": "arn:aws:s3:::al2023-repos-us-east-1-de612dc2/*"
    },
    {
      "Sid": "OwnAccountBucketsOnly",
      "Effect": "Allow",
      "Principal": "*",
      "Action": "s3:*",
      "Resource": "*",
      "Condition": {
        "StringEquals": { "s3:ResourceAccount": "<your account ID>" }
      }
    }
  ]
}
```

Tested in `us-east-1`. AWS's [data perimeter policy examples](https://github.com/aws-samples/data-perimeter-policy-examples)
list the same bucket as `al2023-repos-<region>-de612dc2` for every Region, among other AWS-owned buckets an S3 endpoint
policy may need (Systems Manager's, for example). An endpoint policy never grants anything: it limits what any principal, with any credentials or none, can
reach through the endpoint. Check what else in your VPC reads from buckets you don't own before you apply it.

## Requirements

- **Two AWS accounts you can make a mess in**, neither running anything you care about. The lab account needs an AWS
  Budgets alert. The other account only needs an IAM user (or role) that can manage buckets whose names start with
  `s3exfil-lab-their-`, and nothing else:

  ```json
  {
    "Version": "2012-10-17",
    "Statement": [
      {
        "Sid": "LabBucketsOnly",
        "Effect": "Allow",
        "Action": "s3:*",
        "Resource": ["arn:aws:s3:::s3exfil-lab-their-*", "arn:aws:s3:::s3exfil-lab-their-*/*"]
      }
    ]
  }
  ```

  It can't list the account's buckets; the scripts ask for each bucket by name. Its access key also signs the presigned
  URLs, so deleting the key after the lab ends them.
- Terraform 1.11 or later, the AWS CLI v2, `curl` and Python 3.
- An AWS CLI profile for each account, set in each root's `terraform.tfvars`.

## Running it

```sh
cp terraform/lab/terraform.tfvars.example terraform/lab/terraform.tfvars                # then fill in
cp terraform/their-side/terraform.tfvars.example terraform/their-side/terraform.tfvars  # then fill in
scripts/preflight.sh                       # right accounts? two different ones? budget?

terraform -chdir=terraform/their-side init
terraform -chdir=terraform/their-side apply
scripts/their-urls.sh                      # presigned URLs into SSM in the lab account, valid 12 hours

terraform -chdir=terraform/lab init
terraform -chdir=terraform/lab apply -var-file=steps/0-baseline.tfvars   # the firewall takes about 10 minutes
scripts/collect.sh
```

Then, for each next step, in the order of the table above:

```sh
terraform -chdir=terraform/lab apply -var-file=steps/1-wildcard.tfvars
scripts/collect.sh
```

`collect.sh` waits for two check runs that started after it did (up to 10 minutes; `scripts/collect.sh <minutes> <runs>`
changes both), then saves the reports, the console output, the network settings, the firewall's log lines so far and
which uploads arrived in their buckets, to `captures/raw/<run>/<step>/`. The run folder is `my-run` unless you set
`LAB_RUN`, for example `LAB_RUN=run-4 scripts/collect.sh`; use the same value for every script in one run. Don't edit a
script while a run uses it: bash reads scripts as it goes.

When you're done:

```sh
scripts/refetch-logs.sh                    # before the destroy: the firewall's log lines arrive minutes late
terraform -chdir=terraform/lab destroy -var-file=steps/5-policy-wildcard.tfvars   # the last step you applied
terraform -chdir=terraform/their-side destroy
scripts/their-urls.sh delete
scripts/check-teardown.sh                  # counts what's left in both accounts
python3 scripts/scrub.py                   # captures/raw -> captures/scrubbed
```

Then delete the other account's access key, if you made one for the lab: that also ends any presigned URL it signed.

## Presigned URLs

A presigned URL is a bearer credential until it expires: anyone who has it can upload to that key. Here they are:

- signed on your machine by [`scripts/presign.py`](scripts/presign.py), from credentials that only pass through a pipe
  (the AWS CLI can presign only GET requests, so the script signs PUT requests itself with Signature Version 4, using
  Python's standard library);
- stored in the lab account as an SSM `SecureString`, never in Terraform, so never in its state;
- read by the instance into memory and never printed: reports show the names used and the result, not the URL;
- caught by the scrubber if one ever reached a capture anyway.

## Reading the firewall's logs

- The first rule group only logs (`alert`), so its entries always say `allowed`: it doesn't decide anything. The verdict
  is in the entries of the default action that follow.
- A drop without an SNI is a retransmission of a client hello the firewall already dropped (same destination, several
  each).
- Log lines reach CloudWatch minutes after the traffic, which is why `refetch-logs.sh` exists.
- With the exact allowlist, the instance's public NTP servers are dropped too; it keeps its time through the Amazon Time
  Sync Service (`169.254.169.123`), which never passes the firewall.

## Shortcuts taken

Deliberate, for a lab that lives a few hours. Not how to run this in production:

- One Availability Zone, one firewall endpoint, one NAT gateway.
- Local Terraform state.
- No VPC Flow Logs (the firewall's flow log covers the traffic that matters), no S3 access logs, default encryption for
  buckets and log groups, one-day log retention.
- Open outbound security group rules: the firewall is the control under test, not the security group.

## Licence

[MIT](LICENSE).
