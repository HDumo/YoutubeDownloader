"""Tests for the Premium activation codes and the seller tool.   python3 -I -W ignore tests/license_test.py"""
import importlib.util, json, os, re, subprocess, sys, tempfile, unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOOL = os.path.join(ROOT, "tools", "license", "make_code.py")
spec = importlib.util.spec_from_file_location("make_code", TOOL); MC = importlib.util.module_from_spec(spec); spec.loader.exec_module(MC)


def load_server():
    s = importlib.util.spec_from_file_location("ytdl_server_default_key", os.path.join(ROOT, "mobile", "server", "ytdl_server.py"))
    m = importlib.util.module_from_spec(s); os.environ.pop("YTDL_LICENSE_PUBKEY", None); s.loader.exec_module(m); return m


class Crypto(unittest.TestCase):
    def test_rfc8032_vectors(self):
        vecs = [("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60", "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a", "",
                 "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b"),
                ("4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb", "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c", "72",
                 "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00")]
        for seed, pub, msg, sig in vecs:
            seed, msg = bytes.fromhex(seed), bytes.fromhex(msg)
            self.assertEqual(MC.public_from_seed(seed).hex(), pub)
            self.assertEqual(MC.sign(seed, msg).hex(), sig)
            self.assertTrue(MC.verify(bytes.fromhex(pub), msg, bytes.fromhex(sig)))
            bad = bytearray(bytes.fromhex(sig)); bad[5] ^= 1
            self.assertFalse(MC.verify(bytes.fromhex(pub), msg, bytes(bad)))

    def test_matches_the_cryptography_library(self):
        from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
        from cryptography.hazmat.primitives import serialization as ser
        for _ in range(4):
            k = Ed25519PrivateKey.generate()
            seed = k.private_bytes(ser.Encoding.Raw, ser.PrivateFormat.Raw, ser.NoEncryption())
            m = os.urandom(24)
            self.assertEqual(MC.public_from_seed(seed), k.public_key().public_bytes(ser.Encoding.Raw, ser.PublicFormat.Raw))
            self.assertEqual(MC.sign(seed, m), k.sign(m))

    def test_code_format_and_rejections(self):
        seed = bytes([3]) * 32; pub = MC.public_from_seed(seed)
        code = MC.make_code(seed)
        self.assertRegex(code, r"^YTDP(-[A-Z2-9]{6}){19}-[A-Z2-9]{2}$")
        self.assertTrue(MC.check_code(pub, code))
        self.assertTrue(MC.check_code(pub, "  " + code.lower().replace("-", " ") + "\n"))        # pasted loosely
        self.assertIsNone(MC.check_code(pub, code[:-3] + ("AAA" if code[-3:] != "AAA" else "BBB")))  # tampered
        self.assertIsNone(MC.check_code(MC.public_from_seed(bytes([4]) * 32), code))               # someone else's key
        self.assertIsNone(MC.check_code(pub, code[:-6]))                                            # cut short
        self.assertIsNone(MC.check_code(pub, ""))
        self.assertEqual(len({MC.make_code(seed) for _ in range(20)}), 20)                          # every code is unique


class Tool(unittest.TestCase):
    def run_tool(self, *args, cwd):
        return subprocess.run([sys.executable, "-I", TOOL, *args], capture_output=True, text=True, cwd=cwd)

    def test_init_issue_verify(self):
        with tempfile.TemporaryDirectory() as d:
            keyf = os.path.join(d, "k.json")
            r = self.run_tool("--key-file", keyf, "init", cwd=d); self.assertEqual(r.returncode, 0, r.stderr)
            self.assertEqual(oct(os.stat(keyf).st_mode & 0o777), "0o600")                          # private key file: owner only
            pub = json.load(open(keyf))["public_key_hex"]; self.assertIn(pub, r.stdout)
            self.assertNotEqual(self.run_tool("--key-file", keyf, "init", cwd=d).returncode, 0)      # never overwrites your key
            out = os.path.join(d, "codes.txt")
            r = self.run_tool("--key-file", keyf, "issue", "--count", "3", "--note", "unit test", "--out", out, cwd=d)
            codes = r.stdout.split(); self.assertEqual(len(codes), 3); self.assertEqual(open(out).read().split(), codes)
            for c in codes:
                v = self.run_tool("--key-file", keyf, "verify", c, cwd=d); self.assertEqual(v.returncode, 0); self.assertIn("VALID", v.stdout)
                self.assertEqual(self.run_tool("verify", c, "--public-key", pub, cwd=d).returncode, 0)
            self.assertEqual(self.run_tool("--key-file", keyf, "verify", codes[0][:-4] + "AAAA", cwd=d).returncode, 1)
            log = open(os.path.join(d, "issued-codes.csv")).read().splitlines()
            self.assertEqual(len(log), 4); self.assertIn("unit test", log[1])


class Shipped(unittest.TestCase):
    def test_every_app_carries_the_same_public_key(self):
        pub = open(os.path.join(ROOT, "licensing", "public_key.txt")).read().strip()
        self.assertEqual(len(pub), 64)
        for rel, pat in (("mobile/server/ytdl_server.py", r'or "([0-9a-f]{64})"'), ("mobile/server-go/license.go", r'defaultPubKey\s*=\s*"([0-9a-f]{64})"'),
                         ("YouTubeMP3.ps1", r"else \{ '([0-9a-f]{64})' \}")):
            found = re.findall(pat, open(os.path.join(ROOT, rel), encoding="utf-8").read())
            self.assertEqual(found, [pub], rel)

    def test_real_seller_key_makes_codes_the_shipped_apps_accept(self):
        keyf = os.path.join(ROOT, ".secrets", "license-key.json")
        if not os.path.exists(keyf):
            self.skipTest("the private signing key is not on this machine (that is correct for a clean checkout)")
        seed = bytes.fromhex(json.load(open(keyf))["private_seed_hex"])
        self.assertEqual(MC.public_from_seed(seed).hex(), open(os.path.join(ROOT, "licensing", "public_key.txt")).read().strip())
        server = load_server()                                    # default (real) key, no test override
        code = MC.make_code(seed)
        self.assertTrue(server.check_license_code(code))
        self.assertIsNone(server.check_license_code(MC.make_code(bytes([1]) * 32)))


if __name__ == "__main__":
    unittest.main(verbosity=2)
