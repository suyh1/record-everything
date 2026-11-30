"""Verify one Android ABI package and, for offline signing, its main-build payload."""

import argparse
import re
import stat
import subprocess
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZIP_STORED, ZipFile

# Android ELF class, e_machine, and the Flutter SDK's split versionCode offset.
ABIS = {"armeabi-v7a": (1, 40, 1000), "arm64-v8a": (2, 183, 2000), "x86_64": (2, 62, 4000)}
SIGNATURE_MEMBER = re.compile(r"META-INF/([A-Z0-9_-]{1,8})\.(SF|RSA|DSA|EC)")
# Build Tools 37 identifies the signer by scheme and may include a v3 SDK range.
SIGNER_LABEL = re.compile(
    r"Signer #1|V[12] Signer:|V3\.[01] Signer:"
    r"(?: \(minSdkVersion=[0-9]+(?: \(dev release=true\))?, maxSdkVersion=[0-9]+\))?"
)
BLOCK = 1024 * 1024


def require(condition, message):
    if not condition:
        raise ValueError(message)


def verify_signature(tool, apk, certificate=None, v1=False):
    command = [tool, "verify", "--verbose", "--print-certs"]
    if v1:
        # Ask apksigner to exercise JAR verification even on an app targeting API 24+.
        command += ["--min-sdk-version", "23", "--max-sdk-version", "23"]
    result = subprocess.run([*command, apk], check=True, capture_output=True, text=True)
    output = result.stdout
    counts = re.findall(r"^Number of signers: (.*)$", output, re.M)
    require(counts == ["1"], f"{apk}: expected one signer")
    certificates = [(label, digest) for label, digest in
                    re.findall(r"^(.+) certificate SHA-256 digest: (.*)$", output, re.M)
                    if label not in ("Source Stamp Signer", "Source Stamp Signer:")]
    require(len(certificates) == 1, f"{apk}: expected one signing certificate digest")
    label, digest = certificates[0]
    require(SIGNER_LABEL.fullmatch(label) and re.fullmatch(r"[0-9a-fA-F]{64}", digest),
            f"{apk}: invalid signing certificate digest or signer label")
    actual = digest.lower()
    if certificate is not None:
        require(actual == certificate, f"{apk}: signing certificate does not match the release fingerprint")
    scheme = r"v1" if v1 else r"v(?:2|3|3\.1)"
    require(re.search(rf"^Verified using {scheme} scheme [^\n]*: true$", output, re.M),
            f"{apk}: required signature scheme was not verified")
    return actual


def entries(archive):
    indexed = {}
    for item in archive.infolist():
        name = item.filename
        canonical = name.removesuffix("/")
        parts = canonical.split("/")
        mode = item.external_attr >> 16
        require(name == item.orig_filename and not any(ord(c) < 32 or ord(c) == 127 for c in name)
                and "\\" not in name and ":" not in name and all(p not in ("", ".", "..") for p in parts),
                f"{archive.filename}: non-canonical ZIP member")
        require(canonical not in indexed, f"{archive.filename}: duplicate member {name}")
        require(not item.flag_bits & 1 and item.compress_type in (ZIP_STORED, ZIP_DEFLATED)
                and stat.S_IFMT(mode) in (0, stat.S_IFDIR if item.is_dir() else stat.S_IFREG),
                f"{archive.filename}: unsupported member {name}")
        require(not item.is_dir() or item.file_size == 0, f"{archive.filename}: directory has data")
        indexed[canonical] = item
    files = {name for name, item in indexed.items() if not item.is_dir()}
    for name in indexed:
        parents = name.split("/")[:-1]
        require(not any("/".join(parents[:i+1]) in files for i in range(len(parents))),
                f"{archive.filename}: file also used as a directory in {name}")
    return indexed


def payload(tool, archive, indexed, signer):
    # A signature-like filename alone is not an exemption. Require a manifest,
    # one matching signature-file/block pair, and a valid single-signer v1 signature.
    groups = {}
    for name in indexed:
        match = SIGNATURE_MEMBER.fullmatch(name)
        if match:
            groups.setdefault(match[1], {})[match[2]] = name
    if not groups:
        return indexed
    require(len(groups) == 1 and "META-INF/MANIFEST.MF" in indexed,
            f"{archive.filename}: incomplete JAR signature set")
    members = next(iter(groups.values()))
    require("SF" in members and len(members) == 2, f"{archive.filename}: incomplete JAR signature pair")
    verify_signature(tool, archive.filename, signer, v1=True)
    excluded = {"META-INF/MANIFEST.MF", *members.values()}
    return {name: item for name, item in indexed.items() if name not in excluded}


def compare_payload(tool, candidate, candidate_index, signer, reference_path):
    reference_signer = verify_signature(tool, reference_path)
    with ZipFile(reference_path) as reference:
        expected = payload(tool, reference, entries(reference), reference_signer)
        actual = payload(tool, candidate, candidate_index, signer)
        require(candidate.comment == reference.comment, "APK ZIP comment differs from the main build")
        require(list(actual) == list(expected), "APK payload entries or order differ from the main build")
        # Signing may move local offsets for alignment. Preserve the individual
        # payloads and their central-directory metadata, including extra fields.
        metadata = ("filename", "file_size", "compress_size", "compress_type", "CRC", "date_time",
                    "create_system", "create_version", "extract_version", "flag_bits",
                    "internal_attr", "external_attr", "extra", "comment")
        for name, source in expected.items():
            item = actual[name]
            require(all(getattr(item, field) == getattr(source, field) for field in metadata),
                    f"APK payload metadata differs for {name}")
            with reference.open(source) as left, candidate.open(item) as right:
                while True:
                    chunk = left.read(BLOCK)
                    require(chunk == right.read(BLOCK), f"APK payload differs for {name}")
                    if not chunk:
                        break


def verify(args):
    certificate = None
    if args.certificate:
        text = args.certificate.read_bytes()
        require(re.fullmatch(rb"[0-9a-f]{64}\r?\n?", text), "Invalid release certificate fingerprint file")
        certificate = text.decode("ascii").strip()
    require(args.reference is None or certificate is not None, "Offline comparison requires a pinned certificate")
    tool = args.tools / "apksigner"
    signer = verify_signature(tool, args.apk, certificate)
    elf_class, machine, offset = ABIS[args.abi]
    with ZipFile(args.apk) as archive:
        indexed = entries(archive)
        if args.reference:
            compare_payload(tool, archive, indexed, signer, args.reference)
        libs = [name for name in indexed if name.startswith("lib/") and not indexed[name].is_dir()]
        expected = {f"lib/{args.abi}/{lib}" for lib in ("libapp.so", "libflutter.so", "libsqlite3.so")}
        require(expected.issubset(libs), f"{args.apk}: missing required native libraries")
        for name in libs:
            require(re.fullmatch(rf"lib/{re.escape(args.abi)}/[^/]+\.so", name),
                    f"{args.apk}: unexpected native library {name}")
            with archive.open(indexed[name]) as library:
                header = library.read(20)
            require(header[:6] == b"\x7fELF" + bytes([elf_class, 1])
                    and int.from_bytes(header[18:20], "little") == machine,
                    f"{args.apk}: incorrect ELF architecture for {name}")
    badging = subprocess.check_output([args.tools / "aapt", "dump", "badging", args.apk], text=True)
    identity = re.search(r"^package: name='([^']*)' versionCode='(\d+)' versionName='([^']*)'", badging, re.M)
    require(identity and identity.groups() == ("io.github.suyh1.record_everything",
            str(args.build_number + offset), args.version), f"{args.apk}: incorrect application ID or version")
    subprocess.run([args.tools / "zipalign", "-c", "-P", "16", "4", args.apk], check=True)
    print(f"Verified {args.apk.name} ({args.abi}, {args.version}).")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apk", type=Path, required=True)
    parser.add_argument("--abi", choices=ABIS, required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--build-number", type=int, required=True)
    parser.add_argument("--tools", type=Path, required=True)
    parser.add_argument("--reference", type=Path)
    parser.add_argument("--certificate", type=Path)
    verify(parser.parse_args())
