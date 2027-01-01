"""Compare the pinned GitHub recursive trees and tarballs with Box and PR 152."""
import csv
import gzip
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tarfile

root = Path(sys.argv[1])
base = Path("dev/log/issues/151/pulls/152/templates")
out = Path("dev/log/issues/154/pulls/155/templates")
revisions = dict(line.split() for line in (out / "revisions.txt").read_text().splitlines())
box = {row.split("\t", 1)[1]: row.split()[2] for row in subprocess.check_output(
    ["git", "ls-tree", "-r", "e5b9e79"], text=True).splitlines()}
additions = {
    "scripts/check-desktop-payload.sh": "no Electron release",
    "scripts/check-release-identity.mjs": "scripts/release/check-publication.sh",
    "scripts/check-stored-analysis.mjs": "security.yml and scripts/ci/check-codeql-upload.sh",
    "scripts/check-tool-freshness.mjs": "workflow pins and dependency policy",
    "scripts/green-base.mjs": "scripts/ci/detect-changes.sh",
    "scripts/preview-paths.mjs": "no preview image writer",
    "scripts/required-jobs.mjs": "scripts/ci/check-pipeline-status.sh",
    "scripts/audit-script-dependencies.py": "CI helpers use standard libraries",
    "scripts/prepare-codecov-trust.sh": "no Codecov uploader",
    "scripts/release-safeguards.test.mjs": "experiments/test-issue117-*.sh",
    "scripts/verify-manifest.sh": "scripts/release/image-inventory.sh and registry-probe.sh",
    "scripts/check-codeql-upload.sh": "security.yml and scripts/ci/check-codeql-upload.sh",
    "scripts/prepare-codecov-signer.sh": "no Codecov uploader",
    ".github/actions/artifact-transport/search.mjs": "Box uploads without cross-run retrieval",
}

for lang in ("js", "rust", "python", "php"):
    with gzip.open(base / f"{lang}.tsv.gz", "rt") as stream:
        prior = {row["path"]: row for row in csv.DictReader(stream, delimiter="\t")}
    tree = json.loads((root / f"{lang}.json").read_text())
    assert tree["sha"] == revisions[lang] and not tree["truncated"]
    blobs = {item["path"]: item for item in tree["tree"] if item["type"] == "blob"}
    seen = set()
    with tarfile.open(root / f"{lang}.tar.gz", "r|gz") as archive:
        for item in archive:
            if item.isdir():
                continue
            path = item.name.split("/", 1)[1]
            payload = item.linkname.encode() if item.issym() else archive.extractfile(item).read()
            digest = hashlib.sha1(f"blob {len(payload)}\0".encode() + payload,
                                  usedforsecurity=False).hexdigest()
            assert digest == blobs[path]["sha"] and len(payload) == blobs[path]["size"], path
            seen.add(path)
    assert seen == blobs.keys()
    with gzip.open(out / f"{lang}.tsv.gz", "wt") as stream:
        writer = csv.writer(stream, delimiter="\t", lineterminator="\n")
        writer.writerow("path blob bytes box_path_match role box_comparison change_since_152".split())
        for path, blob in sorted(blobs.items()):
            sha = blob["sha"]
            match = "identical" if box.get(path) == sha else "different" if path in box else "absent"
            prev = prior.get(path, {})
            delta = "unchanged" if prev.get("blob") == sha else "changed" if prev else "new"
            role = prev.get("role", "script" if path.startswith("scripts/") else
                            "action" if path.startswith(".github/actions/") else "other")
            mapping = additions.get(path, prev.get("box_comparison", "template sources, docs, fixtures or logs"))
            writer.writerow([path, sha, blob["size"], match, role, mapping, delta])
    print(lang, len(seen), "verified blobs,", len(set(prior) - seen), "removed since PR 152")
