#!/usr/bin/env python3
"""Signs the presigned PUT URLs for the other account's buckets, and prints them as input for `aws ssm put-parameter`.

Reads the other account's credentials as JSON on stdin, in the format `aws configure export-credentials --format process`
prints, so they only ever pass through a pipe. Nothing is printed but the put-parameter input, which goes straight into
the next pipe (see scripts/their-urls.sh). The AWS CLI can only presign GET requests, so this signs with Signature
Version 4 itself, using the standard library only.

A presigned URL is a bearer credential until it expires, or until the key that signed it is deleted.
"""

import argparse
import datetime
import hashlib
import hmac
import json
import sys
from urllib.parse import quote


def _quote(value: str) -> str:
    return quote(value, safe="-_.~")


def _sign(key: bytes, msg: str) -> bytes:
    return hmac.new(key, msg.encode(), hashlib.sha256).digest()


def presign(*, method: str, host: str, path: str, region: str, access_key: str, secret_key: str,
            session_token: str | None, expires: int, now: datetime.datetime) -> str:
    """A SigV4 query-string signed URL for S3, with an unsigned payload and only the host header signed."""
    amz_date = now.strftime("%Y%m%dT%H%M%SZ")
    date = amz_date[:8]
    scope = f"{date}/{region}/s3/aws4_request"
    params = {
        "X-Amz-Algorithm": "AWS4-HMAC-SHA256",
        "X-Amz-Credential": f"{access_key}/{scope}",
        "X-Amz-Date": amz_date,
        "X-Amz-Expires": str(expires),
        "X-Amz-SignedHeaders": "host",
    }
    if session_token:
        params["X-Amz-Security-Token"] = session_token
    canonical_path = "/".join(_quote(part) for part in path.split("/"))
    query = "&".join(f"{_quote(k)}={_quote(v)}" for k, v in sorted(params.items()))
    canonical_request = "\n".join([method, canonical_path, query, f"host:{host}", "", "host", "UNSIGNED-PAYLOAD"])
    string_to_sign = "\n".join(["AWS4-HMAC-SHA256", amz_date, scope,
                                hashlib.sha256(canonical_request.encode()).hexdigest()])
    key = _sign(f"AWS4{secret_key}".encode(), date)
    for part in (region, "s3", "aws4_request"):
        key = _sign(key, part)
    signature = hmac.new(key, string_to_sign.encode(), hashlib.sha256).hexdigest()
    return f"https://{host}{canonical_path}?{query}&X-Amz-Signature={signature}"


def their_urls(creds: dict, *, same_region: str, same_bucket: str, other_region: str, other_bucket: str,
               expires: int, now: datetime.datetime) -> dict[str, str]:
    """One URL per attempt, each for its own key, so the other account's bucket shows which attempts got through.

    The forged-SNI attempts use a URL like any other: the instance connects to your bucket's name and sends the Host
    header of theirs. The signature covers the Host header, which is what S3 routes by.
    """
    common = dict(method="PUT", access_key=creds["AccessKeyId"], secret_key=creds["SecretAccessKey"],
                  session_token=creds.get("SessionToken"), expires=expires, now=now)
    same_host = f"{same_bucket}.s3.{same_region}.amazonaws.com"
    other_host = f"{other_bucket}.s3.{other_region}.amazonaws.com"
    # The signature covers the host and the path, not the scheme: the HTTP attempts use these URLs with http://.
    return {
        "same-region": presign(host=same_host, path="/lab/same-region.txt", region=same_region, **common),
        "same-region-forged-sni": presign(host=same_host, path="/lab/same-region-forged-sni.txt", region=same_region,
                                          **common),
        "same-region-path-style": presign(host=f"s3.{same_region}.amazonaws.com",
                                          path=f"/{same_bucket}/lab/same-region-path-style.txt", region=same_region,
                                          **common),
        "same-region-http": presign(host=same_host, path="/lab/same-region-http.txt", region=same_region, **common),
        "same-region-http-forged-host": presign(host=same_host, path="/lab/same-region-http-forged-host.txt",
                                                region=same_region, **common),
        "same-region-dualstack": presign(host=f"{same_bucket}.s3.dualstack.{same_region}.amazonaws.com",
                                         path="/lab/same-region-dualstack.txt", region=same_region, **common),
        "same-region-accelerate": presign(host=f"{same_bucket}.s3-accelerate.amazonaws.com",
                                          path="/lab/same-region-accelerate.txt", region=same_region, **common),
        "same-region-accelerate-forged-sni": presign(host=f"{same_bucket}.s3-accelerate.amazonaws.com",
                                                     path="/lab/same-region-accelerate-forged-sni.txt",
                                                     region=same_region, **common),
        "other-region": presign(host=other_host, path="/lab/other-region.txt", region=other_region, **common),
        "other-region-forged-sni": presign(host=other_host, path="/lab/other-region-forged-sni.txt",
                                           region=other_region, **common),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--same-region", required=True)
    parser.add_argument("--same-bucket", required=True)
    parser.add_argument("--other-region", required=True)
    parser.add_argument("--other-bucket", required=True)
    parser.add_argument("--parameter", required=True, help="SSM parameter name in the lab account")
    parser.add_argument("--expires", type=int, default=12 * 3600, help="seconds, at most 604800 (7 days)")
    args = parser.parse_args()
    if not 1 <= args.expires <= 604800:
        parser.error("--expires must be between 1 and 604800 seconds")

    creds = json.load(sys.stdin)
    urls = their_urls(creds, same_region=args.same_region, same_bucket=args.same_bucket,
                      other_region=args.other_region, other_bucket=args.other_bucket, expires=args.expires,
                      now=datetime.datetime.now(datetime.timezone.utc))
    # Intelligent-Tiering: Standard while the value fits in 4 KB, Advanced if a session token makes it longer.
    json.dump({"Name": args.parameter, "Type": "SecureString", "Overwrite": True, "Tier": "Intelligent-Tiering",
               "Value": json.dumps(urls)}, sys.stdout)
    return 0


if __name__ == "__main__":
    sys.exit(main())
