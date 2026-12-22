#!/usr/bin/env python3
"""Verify UTF-8 (no BOM), pure LF, local markdown links, and dual-workspace SHA-256 mirror for Report 42."""
import hashlib
import os
import re
import sys

MAIN_MD = r"G:\学习资料\HRG\HRG_WA\google_md"
MIRROR_MD = r"G:\HRG_WA\google_md"
TARGET_FILES = [
    "42_第84至86号实验全景审计_第85D号分时量化全温全Q全通闭环与第86B号短脉冲三源防护实证_20261222.md",
    "README.md",
    "HRG_WA_google.md",
    "37_论文写作双范式长期记忆_技巧型与工况故事型_20261217.md",
]

LINK_RE = re.compile(r"\[[^\]]+\]\(([^)]+)\)")


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def check_file(name: str, check_mirror: bool = True) -> list[str]:
    errs = []
    p_main = os.path.join(MAIN_MD, name)
    if not os.path.isfile(p_main):
        return [f"MISSING_MAIN: {p_main}"]
    raw = open(p_main, "rb").read()
    if raw.startswith(b"\xef\xbb\xbf"):
        errs.append(f"HAS_BOM: {name}")
    if b"\r\n" in raw:
        errs.append(f"HAS_CRLF: {name}")
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError as exc:
        return [f"BAD_UTF8: {name}: {exc}"]
    if "\ufffd" in text:
        errs.append(f"REPLACEMENT_CHAR: {name}")

    # Check relative links in Report 42
    if name.startswith("42_"):
        for m in LINK_RE.finditer(text):
            tgt = m.group(1).strip()
            if tgt.startswith(("http://", "https://", "file://", "#")):
                continue
            tgt_path = tgt.split("#", 1)[0]
            resolved = os.path.normpath(os.path.join(MAIN_MD, tgt_path))
            if not os.path.exists(resolved):
                errs.append(f"BROKEN_LINK in {name}: {tgt} -> {resolved}")

    if check_mirror:
        p_mir = os.path.join(MIRROR_MD, name)
        if not os.path.isfile(p_mir):
            errs.append(f"MISSING_MIRROR: {p_mir}")
        elif sha256_file(p_main) != sha256_file(p_mir):
            errs.append(f"MIRROR_SHA_MISMATCH: {name}")
    return errs


def main() -> int:
    check_mirror = "--no-mirror" not in sys.argv
    all_errs = []
    for name in TARGET_FILES:
        errs = check_file(name, check_mirror=check_mirror)
        all_errs.extend(errs)
        if not errs:
            p_main = os.path.join(MAIN_MD, name)
            print(f"OK  {name}  sha256={sha256_file(p_main)[:12]}")
    if all_errs:
        for e in all_errs:
            print("ERR", e)
        return 1
    print("REPORT42_INTEGRITY_PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
