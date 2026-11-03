#!/usr/bin/env python3
"""Check tracked and unignored files without printing potentially secret contents."""
from pathlib import Path
import re
import subprocess
import sys

names = subprocess.check_output(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"]).split(b"\0")
private_suffixes = {".p8", ".p12", ".pfx", ".key", ".pem", ".cer", ".csr", ".mobileprovision", ".provisionprofile", ".log"}
patterns = [rb"-----BEGIN (?:RSA |EC |ENCRYPTED )?PRIVATE KEY-----", rb"AuthKey_[A-Z0-9]{10}\.p8", rb"/" + rb"Users/[^/\s]+/", rb"gh[pousr]_[A-Za-z0-9]{30,}"]
failed = []
for raw in sorted(set(names)):
    if not raw:
        continue
    path = Path(raw.decode())
    if not path.is_file():
        continue
    if path.suffix.lower() in private_suffixes or path.name == ".env" or path.name.startswith(".env.") and path.name != ".env.example":
        failed.append((str(path), "private artifact or configuration"))
        continue
    content = path.read_bytes()
    if any(re.search(pattern, content) for pattern in patterns):
        failed.append((str(path), "private key, credential path, token, or machine-specific home path"))
for name, reason in failed:
    print(f"FAIL {name}: {reason}")
if failed:
    sys.exit(1)
print("Public-file check passed (tracked and unignored files; not a comprehensive secret scanner).")
