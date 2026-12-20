"""Verify a built Friendify release AAB actually carries its release configuration.

Catches the failure mode where `flutter build appbundle --release` succeeds but the
required --dart-define values were never supplied, producing a signed artifact in
which voice calling and the legal/support links are dead.

Secret-safe: the Agora App ID is compared by SHA-256 only. No credential value is
ever printed, and no value is written to disk.

Usage:
  python scripts/verify_release_aab.py <aab-path> --expect-package com.powerx.friendify \
      --expect-url <https-url> [--expect-url ...] --agora-id-sha256 <hex>
Exit code 0 = all checks passed, 1 = at least one check failed.
"""

import argparse
import hashlib
import re
import struct
import sys
import zipfile

ASCII_RUN = re.compile(rb"[\x20-\x7e]{4,300}")
HEX32 = re.compile(r"(?<![0-9a-f])[0-9a-f]{32}(?![0-9a-f])")

# Strings known to be compile-time constants in Friendify's source. They act as a
# positive control: if these are missing the scan is unreliable and "absence" of a
# define value proves nothing.
CONTROL_STRINGS = [
    "An independent product, owned & published by PowerX.",
    "friendify/native_call_bridge",
    "FRIENDIFY_AGORA_APP_ID",
]


def ascii_blob(data):
    return "\n".join(s.decode("ascii", "ignore") for s in ASCII_RUN.findall(data))


def min_pt_load_align(data):
    """Smallest PT_LOAD p_align in an ELF image, or None if not an ELF."""
    if data[:4] != b"\x7fELF":
        return None
    is64 = data[4] == 2
    end = "<" if data[5] == 1 else ">"
    if is64:
        phoff = struct.unpack_from(end + "Q", data, 32)[0]
        phentsize = struct.unpack_from(end + "H", data, 54)[0]
        phnum = struct.unpack_from(end + "H", data, 56)[0]
    else:
        phoff = struct.unpack_from(end + "I", data, 28)[0]
        phentsize = struct.unpack_from(end + "H", data, 42)[0]
        phnum = struct.unpack_from(end + "H", data, 44)[0]
    aligns = []
    for i in range(phnum):
        off = phoff + i * phentsize
        if struct.unpack_from(end + "I", data, off)[0] != 1:  # PT_LOAD
            continue
        aligns.append(
            struct.unpack_from(end + ("Q" if is64 else "I"), data, off + (48 if is64 else 28))[0]
        )
    return min(aligns) if aligns else 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("aab")
    ap.add_argument("--expect-package", required=True)
    ap.add_argument("--expect-url", action="append", default=[])
    ap.add_argument("--agora-id-sha256", default="")
    ap.add_argument("--forbid-string", action="append", default=[])
    args = ap.parse_args()

    failures = []
    notes = []

    z = zipfile.ZipFile(args.aab)
    names = z.namelist()

    # ---- package identity -------------------------------------------------
    manifest = z.read("base/manifest/AndroidManifest.xml")

    def in_manifest(text):
        return text.encode() in manifest or text.encode("utf-16-le") in manifest

    if in_manifest(args.expect_package):
        notes.append("package id present: %s" % args.expect_package)
    else:
        failures.append("package id %s NOT found in bundled manifest" % args.expect_package)

    for stale in ("com.powerlabs", "com.friendify.app", "com.example"):
        if in_manifest(stale):
            failures.append("stale package reference present in manifest: %s" % stale)

    # ---- signing ----------------------------------------------------------
    sig = [n for n in names if n.startswith("META-INF/") and n.rsplit(".", 1)[-1] in ("RSA", "DSA", "EC")]
    if sig:
        notes.append("signature block present: %s" % ", ".join(sig))
    else:
        failures.append("AAB is NOT signed (no META-INF signature block)")

    # ---- Dart snapshot: did the --dart-define values actually land? --------
    snap_name = "base/lib/arm64-v8a/libapp.so"
    if snap_name not in names:
        failures.append("missing %s - cannot verify release configuration" % snap_name)
    else:
        blob = ascii_blob(z.read(snap_name))

        missing_control = [c for c in CONTROL_STRINGS if c not in blob]
        if missing_control:
            failures.append(
                "positive control failed (%d/%d source constants not found) - "
                "configuration scan is unreliable" % (len(missing_control), len(CONTROL_STRINGS))
            )
        else:
            notes.append("positive control passed (%d/%d source constants found)" % (
                len(CONTROL_STRINGS), len(CONTROL_STRINGS)))

            for url in args.expect_url:
                if url in blob:
                    notes.append("configured URL embedded: %s" % url)
                else:
                    failures.append("configured URL MISSING from build: %s" % url)

            if args.agora_id_sha256:
                digests = {hashlib.sha256(t.encode()).hexdigest() for t in set(HEX32.findall(blob))}
                if args.agora_id_sha256.lower() in digests:
                    notes.append("Agora App ID embedded and matches expected fingerprint")
                else:
                    failures.append(
                        "Agora App ID NOT embedded (expected fingerprint absent) - "
                        "voice calling would be dead in this build"
                    )

            for forbidden in args.forbid_string:
                if forbidden and forbidden in blob:
                    failures.append("FORBIDDEN value found in client snapshot: %s" % forbidden)

    # ---- 16 KB page alignment (64-bit ABIs only) --------------------------
    per_abi = {}
    for info in z.infolist():
        if not info.filename.endswith(".so"):
            continue
        parts = info.filename.split("/")
        if len(parts) < 3 or parts[0] != "base" or parts[1] != "lib":
            continue
        abi = parts[2]
        align = min_pt_load_align(z.read(info.filename))
        if align is None:
            continue
        ok, bad = per_abi.get(abi, (0, 0))
        if align >= 16384:
            per_abi[abi] = (ok + 1, bad)
        else:
            per_abi[abi] = (ok, bad + 1)

    for abi in sorted(per_abi):
        ok, bad = per_abi[abi]
        if abi in ("arm64-v8a", "x86_64"):
            if bad:
                failures.append("16 KB alignment FAILED for %s (%d of %d libs)" % (abi, bad, ok + bad))
            else:
                notes.append("16 KB alignment OK for %s (%d/%d)" % (abi, ok, ok + bad))
        else:
            notes.append("%s is 32-bit; 16 KB requirement not applicable (%d/%d aligned)" % (abi, ok, ok + bad))

    # ---- report -----------------------------------------------------------
    print("Verifying: %s" % args.aab)
    for n in notes:
        print("  [OK]   %s" % n)
    for f in failures:
        print("  [FAIL] %s" % f)
    print("")
    if failures:
        print("RESULT: FAILED (%d problem(s))" % len(failures))
        return 1
    print("RESULT: PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
