#!/usr/bin/env python3
"""Prints JSON with a throwaway public key and a few codes (valid, other key, formats) for the PowerShell tests."""
import importlib.util, json, os
here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("mc", os.path.join(here, "..", "..", "tools", "license", "make_code.py"))
mc = importlib.util.module_from_spec(spec); spec.loader.exec_module(mc)
seed = bytes([7]) * 32
code = mc.make_code(seed)
print(json.dumps({
    "pub": mc.public_from_seed(seed).hex(), "code": code, "id": mc.check_code(mc.public_from_seed(seed), code)[1],
    "other": mc.make_code(bytes([9]) * 32),
    "tampered": code[:-4] + ("AAAA" if not code.endswith("AAAA") else "BBBB"),
    "messy": "  " + code.lower().replace("-", " ") + "\n",
}))
