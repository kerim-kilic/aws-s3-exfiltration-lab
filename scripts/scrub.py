#!/usr/bin/env python3
"""Copies captures/raw to captures/scrubbed with account, bucket, resource, credential and public address details replaced.

Each real value gets a stable placeholder (subnet-EXAMPLE1, 203.0.113.1, ...), so readers can still follow which
resource is which across files. Your bucket and the other account's buckets keep their role in the name
(s3exfil-lab-yours-EXAMPLE1, s3exfil-lab-their-same-EXAMPLE2), because that difference is the point of the lab.

The checks never print a presigned URL, but anything that looks like one (a signature, a credential scope, a session
token) is replaced anyway, and counted as a leftover if it survives. Private IPv4 addresses stay.
"""

import ipaddress
import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RAW = ROOT / "captures" / "raw"
OUT = ROOT / "captures" / "scrubbed"

KEEP_V4 = [
    ipaddress.ip_network(n)
    for n in ("10.0.0.0/8", "100.64.0.0/10", "172.16.0.0/12", "192.168.0.0/16", "169.254.0.0/16", "127.0.0.0/8",
              "0.0.0.0/8", "192.0.2.0/24", "198.51.100.0/24", "203.0.113.0/24", "198.18.0.0/15")
]
# Placeholders for public IPv4 addresses: the three documentation ranges (RFC 5737), then the benchmarking range
# 198.18.0.0/15 (RFC 2544), which is never routed on the internet either.
DOC_V4 = ["203.0.113", "198.51.100", "192.0.2"]
BENCH_V4 = int(ipaddress.IPv4Address("198.18.0.0"))

BUCKET = re.compile(r"\bs3exfil-lab-(yours|their-same|their-other)-[0-9a-z]{6,}")
# Stops at a backslash too: inside a JSON-encoded log line the value ends with \", and the backslash must stay.
PRESIGN = re.compile(r"\b(X-Amz-(?:Signature|Credential|Security-Token))=[^\s&\"'<>\\]+")
ACCESS_KEY = re.compile(r"\b(AKIA|ASIA|AROA|AIDA|AGPA|ANPA)[A-Z0-9]{12,}(:[^\s\"',]+)?")
ACCOUNT = re.compile(r"\b\d{12}\b")

mappings: dict[str, dict[object, str]] = {}


def placeholder(kind: str, value, fmt) -> str:
    table = mappings.setdefault(kind, {})
    if value not in table:
        table[value] = fmt(len(table) + 1)
    return table[value]


def doc_v4(n: int) -> str:
    if n <= 254 * len(DOC_V4):
        prefix, host = divmod(n - 1, 254)
        return f"{DOC_V4[prefix]}.{host + 1}"
    n -= 254 * len(DOC_V4)
    if n >= 2 ** 17 - 1:
        raise SystemExit("More distinct public IPv4 addresses than placeholders.")
    return str(ipaddress.IPv4Address(BENCH_V4 + n))


def scrub_v4(text: str) -> str:
    try:
        ip = ipaddress.IPv4Address(text)
    except ValueError:
        return text
    if any(ip in net for net in KEEP_V4):
        return text
    return placeholder("ipv4", text, doc_v4)


RULES = [
    # Bucket names first: their random suffix is all digits, and must not be read as an account ID.
    (BUCKET, lambda m: placeholder("bucket", m.group(0), lambda n: f"s3exfil-lab-{m.group(1)}-EXAMPLE{n}")),
    (PRESIGN, lambda m: f"{m.group(1)}=REDACTED"),
    # Network Firewall's update token in Terraform output: a concurrency token, not a secret, but it looks like one.
    (re.compile(r'(update_token\s*=\s*)"[^"]+"'), lambda m: f'{m.group(1)}"REDACTED"'),
    # Principals and sessions, before the account ID rule eats their digits.
    (re.compile(r"arn:aws:(iam|sts)::\d{12}:(user|assumed-role|role|federated-user)/[^\s\"',]+"),
     lambda m: placeholder("principal", m.group(0),
                           lambda n: f"arn:aws:{m.group(1)}::111122223333:{m.group(2)}/EXAMPLE{n}")),
    (ACCESS_KEY, lambda m: placeholder("unique-id", m.group(0), lambda n: f"AKIAEXAMPLE{n}")),
    # Every account ID becomes one of two placeholders, so "yours" and "theirs" stay apart.
    (ACCOUNT, lambda m: placeholder("account", m.group(0), lambda n: ["111122223333", "444455556666"][min(n, 2) - 1])),
    (re.compile(r"\b(vpc|subnet|eni|i|sg|sgr|nat|eipalloc|eipassoc|igw|rtb|rtbassoc|vpce|pl|fl|dopt|acl|ami|vol)"
                r"-[0-9a-f]{8,17}\b"),
     lambda m: placeholder(m.group(1), m.group(0), lambda n: f"{m.group(1)}-EXAMPLE{n}")),
    (re.compile(r"\bip-\d+-\d+-\d+-\d+\.ec2\.internal\b"), lambda m: m.group(0)),
    (re.compile(r"\b(?:\d{1,3}\.){3}\d{1,3}\b"), lambda m: scrub_v4(m.group(0))),
]


def leftovers(text: str) -> int:
    count = len(re.findall(r"\b(?!111122223333|444455556666)\d{12}\b", text))
    count += len(re.findall(r"\bs3exfil-lab-(?:yours|their-same|their-other)-(?!EXAMPLE)[0-9a-z]{6,}", text))
    count += len(re.findall(r"X-Amz-(?:Signature|Credential|Security-Token)=(?!REDACTED)", text))
    count += len(re.findall(r"\b(?:AKIA|ASIA)(?!EXAMPLE)[A-Z0-9]{12,}", text))
    return count


def scrub(text: str) -> str:
    for pattern, repl in RULES:
        text = pattern.sub(repl, text)
    return text


def main() -> int:
    if not RAW.is_dir():
        print("Nothing to scrub: captures/raw does not exist.", file=sys.stderr)
        return 1
    if OUT.exists():
        shutil.rmtree(OUT)

    files = 0
    suspicious = 0
    for src in sorted(p for p in RAW.rglob("*") if p.is_file()):
        dst = OUT / src.relative_to(RAW)
        dst.parent.mkdir(parents=True, exist_ok=True)
        clean = scrub(src.read_text(errors="replace"))
        dst.write_text(clean)
        files += 1
        suspicious += leftovers(clean)

    replaced = {kind: len(values) for kind, values in mappings.items()}
    print(f"Scrubbed {files} files into captures/scrubbed. Distinct values replaced: {replaced}")
    # Counts only, so nothing sensitive is printed.
    if suspicious:
        print(f"WARNING: {suspicious} suspicious values remain. Check before committing.", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
