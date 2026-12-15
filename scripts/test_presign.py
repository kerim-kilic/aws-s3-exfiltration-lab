"""Tests for presign.py. Run: python3 -m unittest discover scripts"""

import datetime
import json
import unittest
from urllib.parse import parse_qs, urlsplit

import presign

# AWS's published example for a presigned URL (Amazon S3 API Reference, "Authenticating Requests: Using Query
# Parameters"): example credentials, not real ones.
EXAMPLE = dict(access_key="AKIAIOSFODNN7EXAMPLE", secret_key="wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY",
               session_token=None, region="us-east-1", expires=86400,
               now=datetime.datetime(2013, 5, 24, tzinfo=datetime.timezone.utc))


class PresignTest(unittest.TestCase):
    def test_matches_the_aws_documentation_example(self):
        url = presign.presign(method="GET", host="examplebucket.s3.amazonaws.com", path="/test.txt", **EXAMPLE)
        self.assertEqual(
            url,
            "https://examplebucket.s3.amazonaws.com/test.txt?X-Amz-Algorithm=AWS4-HMAC-SHA256"
            "&X-Amz-Credential=AKIAIOSFODNN7EXAMPLE%2F20130524%2Fus-east-1%2Fs3%2Faws4_request"
            "&X-Amz-Date=20130524T000000Z&X-Amz-Expires=86400&X-Amz-SignedHeaders=host"
            "&X-Amz-Signature=aeeed9bbccd4d02ee5c0109b86d86835f995330da4c265957d157751f604d404",
        )

    def test_session_token_is_signed_and_encoded(self):
        url = presign.presign(method="PUT", host="b.s3.us-east-1.amazonaws.com", path="/k",
                              **{**EXAMPLE, "session_token": "abc/def+ghi="})
        self.assertIn("X-Amz-Security-Token=abc%2Fdef%2Bghi%3D", url)

    def test_their_urls_cover_every_attempt_with_its_own_key_and_host(self):
        creds = {"AccessKeyId": EXAMPLE["access_key"], "SecretAccessKey": EXAMPLE["secret_key"]}
        urls = presign.their_urls(creds, same_region="us-east-1", same_bucket="their-a", other_region="us-west-2",
                                  other_bucket="their-b", expires=3600, now=EXAMPLE["now"])
        split = {name: urlsplit(url) for name, url in urls.items()}
        self.assertEqual(split["same-region"].netloc, "their-a.s3.us-east-1.amazonaws.com")
        self.assertEqual(split["same-region-path-style"].netloc, "s3.us-east-1.amazonaws.com")
        self.assertEqual(split["same-region-path-style"].path, "/their-a/lab/same-region-path-style.txt")
        self.assertEqual(split["other-region-forged-sni"].netloc, "their-b.s3.us-west-2.amazonaws.com")
        self.assertEqual(split["same-region-accelerate"].netloc, "their-a.s3-accelerate.amazonaws.com")
        self.assertEqual(split["same-region-dualstack"].netloc, "their-a.s3.dualstack.us-east-1.amazonaws.com")
        self.assertIn("/us-west-2/s3/", parse_qs(split["other-region"].query)["X-Amz-Credential"][0])
        self.assertEqual(len({s.path for s in split.values()}), len(urls))
        json.dumps(urls)


if __name__ == "__main__":
    unittest.main()
