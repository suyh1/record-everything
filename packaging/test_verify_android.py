import runpy
import unittest
from pathlib import Path
from unittest.mock import patch

verify_signature = runpy.run_path(str(Path(__file__).with_name("verify-android.py")))["verify_signature"]
CERT = "a3" * 32
OTHER = "b4" * 32


def verify_report(*certificates, count="1", v1=False, extra=""):
    scheme = "v1" if v1 else "v2"
    lines = [f"Verified using {scheme} scheme (test): true", f"Number of signers: {count}"]
    lines.extend(f"{label} certificate SHA-256 digest: {digest}" for label, digest in certificates)
    with patch("subprocess.run") as run:
        run.return_value.stdout = "\n".join([*lines, extra])
        return verify_signature("apksigner", "fixture.apk", CERT, v1=v1)


class AndroidSignerTest(unittest.TestCase):
    def test_single_certificate_across_build_tools_versions(self):
        for label in ("Signer #1", "V1 Signer:", "V2 Signer:", "V3.0 Signer:"):
            with self.subTest(label=label):
                self.assertEqual(verify_report((label, CERT.upper()), v1=label == "V1 Signer:"), CERT)

    def test_reject_missing_ambiguous_malformed_or_unpinned_identity(self):
        for certs in ([], [("V2 Signer:", OTHER)], [("Signer #1", "abcd")],
                      [("V2 Signer:", CERT), ("V2 Signer:", CERT)],
                      [("V2 Signer:", CERT), ("V3.0 Signer:", OTHER)],
                      [("V2 Signer:", CERT), ("Unknown Signer:", OTHER)], [("Signer #2", CERT)]):
            with self.subTest(certs=certs), self.assertRaises(ValueError):
                verify_report(*certs)
        for count in ("0", "2", "1\nNumber of signers: 2"):
            with self.subTest(count=count), self.assertRaises(ValueError):
                verify_report(("V2 Signer:", CERT), count=count)

    def test_source_stamp_and_public_key_do_not_establish_app_identity(self):
        for stamp in ("Source Stamp Signer", "Source Stamp Signer:"):
            self.assertEqual(verify_report(("V2 Signer:", CERT), (stamp, OTHER)), CERT)
            with self.assertRaises(ValueError):
                verify_report((stamp, CERT), extra=f"V2 Signer: public key SHA-256 digest: {CERT}")


if __name__ == "__main__":
    unittest.main()
