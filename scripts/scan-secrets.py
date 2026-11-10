#!/usr/bin/env python3
"""Blocks a commit that would add a secret. Scans the staged changes (default) or given files.

Usage:
  scan-secrets.py                    staged additions (the pre-commit hook)
  scan-secrets.py --range A..B       every line added by every commit in A..B (CI: the pushed commits), so a key
                                     added in one commit and removed in the next is still caught
  scan-secrets.py --range --all      every commit in the repo's history
  scan-secrets.py FILE...            whole files

Prints the file, line and kind of each finding, never the secret itself. Exit 1 if anything is found.
Uses gitleaks instead when it's installed (`brew install gitleaks`), since it knows more formats.
A false positive on a line that isn't secret: add `# secret-scan: allow` (or `// secret-scan: allow`) to that line.
A false positive already in history: add `<commit>:<path>:<line>` to `.secretscanignore` with a comment saying why.
"""
import os
import re
import shutil
import subprocess
import sys

PATTERNS = [
    ("OpenAI key", r"\bsk-(?:proj-|svcacct-|admin-)?[A-Za-z0-9_-]{20,}"),
    ("Anthropic key", r"\bsk-ant-[A-Za-z0-9_-]{20,}"),
    ("GitHub token", r"\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{30,}|\bgithub_pat_[A-Za-z0-9_]{40,}"),
    ("AWS access key", r"\b(?:AKIA|ASIA)[A-Z0-9]{16}\b"),
    ("Google API key", r"\bAIza[0-9A-Za-z_-]{35}\b"),
    ("Slack token", r"\bxox[abprs]-[A-Za-z0-9-]{10,}"),
    ("Stripe key", r"\b(?:sk|rk)_live_[A-Za-z0-9]{20,}"),
    ("Private key", r"-----BEGIN (?:RSA |EC |OPENSSH |DSA |PGP )?PRIVATE KEY-----"),
    # Local development databases (localhost, Docker) aren't secrets.
    ("Database URL with password",
     r"\b(?:postgres(?:ql)?|mysql|mongodb(?:\+srv)?|redis)://[^:\s/]+:[^@\s]{6,}@(?!(?:localhost|127\.0\.0\.1|host\.docker\.internal)[:/])"),
    ("JWT", r"\beyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"),
    # A quoted literal assigned to a secret-sounding name, or an env-file line. Not type names (`tokens: Tokens`).
    ("Secret assignment",
     r"(?i)\b\w*(?:secret|token|api_?key|password|passwd)\w*[\"']?\s*[:=]\s*[\"'][A-Za-z0-9_\-+/=.]{16,}[\"']"),
    ("Secret assignment",
     r"^\s*(?:export\s+)?[A-Z0-9_]*(?:SECRET|TOKEN|API_?KEY|PASSWORD)[A-Z0-9_]*=[^\s\"'$]{16,}"),
]
COMPILED = [(kind, re.compile(rx)) for kind, rx in PATTERNS]
SECRET_FILES = re.compile(r"(^|/)(\.env(\..+)?|.*\.p12|.*\.mobileprovision|.*\.pem|id_rsa|id_ed25519|auth\.json)$")
ALLOWED_FILES = re.compile(r"(^|/)\.env\.example$")
ALLOW = "secret-scan: allow"
BINARY = re.compile(r"\.(png|jpe?g|webp|gif|heic|pdf|mp4|mov|wav|m4a|zip|gz|lzfse|sqlite|ttf|otf|car)$", re.I)


def scan_text(path, lines):
    """lines: (line number, text). Returns findings as (path, line, kind)."""
    found = []
    for number, text in lines:
        if ALLOW in text:
            continue
        for kind, rx in COMPILED:
            if rx.search(text):
                found.append((path, number, kind))
                break
    return found


def staged():
    # -z: names separated by NUL, so paths with spaces ("Select Goal/View.swift") stay whole.
    names = [n for n in subprocess.run(["git", "diff", "--cached", "--name-only", "-z", "--diff-filter=ACMR"],
                                       capture_output=True, text=True, check=True).stdout.split("\0") if n]
    found = []
    for name in names:
        if SECRET_FILES.search(name) and not ALLOWED_FILES.search(name):
            found.append((name, 0, "secret file (.env, key, profile, auth.json)"))
            continue
        diff = subprocess.run(["git", "diff", "--cached", "-U0", "--", name],
                              capture_output=True, text=True, check=True).stdout
        lines, number = [], 0
        for line in diff.splitlines():
            hunk = re.match(r"^@@ -\d+(?:,\d+)? \+(\d+)", line)
            if hunk:
                number = int(hunk.group(1))
            elif line.startswith("+") and not line.startswith("+++"):
                lines.append((number, line[1:]))
                number += 1
        found += scan_text(name, lines)
    return found


def commits(spec):
    """Lines added by each commit in `spec` (a range like A..B, or --all), with the commit and path they came from."""
    args = ["git", "log", "-p", "-U0", "--no-color", "--format=COMMIT %h", "--diff-filter=ACMR"]
    args += ["--all"] if spec == "--all" else [spec]
    log = subprocess.run(args, capture_output=True, text=True, errors="replace", check=True).stdout
    found, commit, path, number = [], "", "", 0
    for line in log.splitlines():
        if line.startswith("COMMIT "):
            commit = line[7:]
        elif line.startswith("+++ "):
            path = line[6:] if line.startswith("+++ b/") else line[4:]
            if SECRET_FILES.search(path) and not ALLOWED_FILES.search(path):
                found.append((f"{commit}:{path}", 0, "secret file (.env, key, profile, auth.json)"))
        elif line.startswith("@@"):
            hunk = re.match(r"^@@ -\d+(?:,\d+)? \+(\d+)", line)
            number = int(hunk.group(1)) if hunk else 0
        elif line.startswith("+") and not BINARY.search(path):
            found += scan_text(f"{commit}:{path}", [(number, line[1:])])
            number += 1
    return found


def files(paths):
    found = []
    for path in paths:
        if SECRET_FILES.search(path) and not ALLOWED_FILES.search(path):
            found.append((path, 0, "secret file (.env, key, profile, auth.json)"))
            continue
        if os.path.isdir(path) or not os.path.exists(path) or BINARY.search(path):
            continue  # submodules, links to folders, files deleted since
        with open(path, encoding="utf-8", errors="replace") as f:
            found += scan_text(path, enumerate(f.read().splitlines(), 1))
    return found


def ignored():
    """Reviewed false positives from history, one `<commit>:<path>:<line>` per line, `#` comments."""
    try:
        root = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True).stdout.strip()
        with open(os.path.join(root or ".", ".secretscanignore")) as f:
            return {l.split("#")[0].strip() for l in f if l.split("#")[0].strip()}
    except OSError:
        return set()


def main(argv):
    if not argv and shutil.which("gitleaks") and not os.environ.get("SCAN_SECRETS_BUILTIN"):
        return subprocess.run(["gitleaks", "git", "--staged", "--redact", "--no-banner"]).returncode
    if argv[:1] == ["--range"]:
        if len(argv) != 2:
            print("usage: scan-secrets.py --range A..B | --all")
            return 2
        found = commits(argv[1])
    else:
        found = files(argv) if argv else staged()
    skip = ignored()
    found = [f for f in found if f"{f[0]}:{f[1]}" not in skip]
    for path, line, kind in found:
        print(f"secret-scan: {path}{':' + str(line) if line else ''}: {kind}")
    if found:
        print("secret-scan: commit blocked. Remove the secret (rotate it if it was ever pushed); "
              f"for a false positive add '{ALLOW}' to that line.")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
