"""Tests for scrub.py, with made-up values in the shapes the lab produces. Run: python3 -m unittest discover scripts"""

import json
import unittest

import scrub


class ScrubTest(unittest.TestCase):
    def setUp(self):
        scrub.mappings.clear()

    def test_buckets_keep_their_role_and_lose_their_suffix(self):
        out = scrub.scrub("sni=s3exfil-lab-yours-20261228101500123400000001.s3.us-east-1.amazonaws.com "
                          "host=s3exfil-lab-their-same-20261228101200987600000001.s3.us-east-1.amazonaws.com "
                          "s3exfil-lab-their-other-20261228101200987600000002")
        self.assertEqual(out, "sni=s3exfil-lab-yours-EXAMPLE1.s3.us-east-1.amazonaws.com "
                              "host=s3exfil-lab-their-same-EXAMPLE2.s3.us-east-1.amazonaws.com "
                              "s3exfil-lab-their-other-EXAMPLE3")
        self.assertEqual(scrub.leftovers(out), 0)

    def test_presigned_query_is_redacted(self):
        # Made-up values, put together at run time so the repository's secrets scan doesn't take them for real ones.
        fake_key = "AKIA" + "IOSFODNN7" + "EXAMPLX"
        fake_token = "IQoJ" + "b3JpZ2luX2Vj" + "%2Fabc"
        fake_signature = "aeeed9" + "0" * 58
        text = ("https://b.s3.us-east-1.amazonaws.com/k?X-Amz-Algorithm=AWS4-HMAC-SHA256"
                f"&X-Amz-Credential={fake_key}%2F20261228%2Fus-east-1%2Fs3%2Faws4_request"
                f"&X-Amz-Date=20261228T100000Z&X-Amz-Security-Token={fake_token}"
                f"&X-Amz-Signature={fake_signature}")
        self.assertEqual(scrub.leftovers(text), 4)  # three query values and the access key ID
        out = scrub.scrub(text)
        self.assertNotIn("aeeed9", out)
        self.assertNotIn("IOSFODNN7", out)
        self.assertNotIn("IQoJ", out)
        self.assertIn("X-Amz-Algorithm=AWS4-HMAC-SHA256", out)
        self.assertEqual(scrub.leftovers(out), 0)

    def test_presigned_query_inside_json_encoded_line_stays_valid_json(self):
        fake_signature = "aeeed9" + "0" * 58
        line = json.dumps(json.dumps({"url": f"/key?X-Amz-Signature={fake_signature}", "agent": "curl"}))
        out = scrub.scrub(line)
        self.assertEqual(json.loads(json.loads(out))["url"], "/key?X-Amz-Signature=REDACTED")

    def test_firewall_update_token_is_redacted(self):
        token = "1a2b3c4d" + "-0000-4000-8000-" + "00000000abcd"
        out = scrub.scrub(f'      - update_token = "{token}" -> null')
        self.assertEqual(out, '      - update_token = "REDACTED" -> null')

    def test_two_accounts_stay_apart(self):
        out = scrub.scrub("arn:aws:network-firewall:us-east-1:123456789012:firewall/s3exfil-lab "
                          "arn:aws:s3:::x owned by 210987654321, again 123456789012")
        self.assertEqual(out, "arn:aws:network-firewall:us-east-1:111122223333:firewall/s3exfil-lab "
                              "arn:aws:s3:::x owned by 444455556666, again 111122223333")

    def test_principals_and_access_keys(self):
        out = scrub.scrub("User: arn:aws:iam::210987654321:user/s3exfil-lab-their-side is not authorized; "
                          "key " + "AKIA" + "Z" * 16)
        self.assertEqual(out, "User: arn:aws:iam::111122223333:user/EXAMPLE1 is not authorized; key AKIAEXAMPLE1")
        self.assertEqual(scrub.leftovers(out), 0)

    def test_resource_ids(self):
        out = scrub.scrub("rtb-0123456789abcdef0 -> vpce-0fedcba9876543210 i-0123456789abcdef0 pl-63a5400a")
        self.assertEqual(out, "rtb-EXAMPLE1 -> vpce-EXAMPLE1 i-EXAMPLE1 pl-EXAMPLE1")

    def test_public_addresses_change_private_ones_stay(self):
        out = scrub.scrub('{"src_ip":"10.40.0.12","dest_ip":"52.216.1.2"} 200 52.216.1.2 0.41 via 169.254.169.254')
        self.assertEqual(out, '{"src_ip":"10.40.0.12","dest_ip":"203.0.113.1"} 200 203.0.113.1 0.41 '
                              'via 169.254.169.254')

    def test_times_are_not_touched(self):
        text = "started=20261228T101500Z 2026-12-28T10:15:00.000Z 1767000000000 curl_exit=28"
        self.assertEqual(scrub.scrub(text), text)


if __name__ == "__main__":
    unittest.main()
