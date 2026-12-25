#!/bin/bash
# Recompute the published comparison from the saved evidence, without a registry or Docker.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

python3 -I - <<'PY'
import csv
import hashlib
import json
import re
from pathlib import Path

data = Path("dev/log/issues/149/pulls/150")
study = Path("docs/case-studies/issue-149/CASE-STUDY.md")
text = study.read_text(encoding="utf-8")
gib = 2**30


def rows(name):
    with (data / name).open(encoding="utf-8") as file:
        yield from csv.DictReader(file, delimiter="\t")


layers = {}
digests = set()
for row in rows("box-layers.tsv"):
    assert re.fullmatch("sha256:[a-f0-9]{64}", row["digest"])
    assert row["id"] not in layers and row["digest"] not in digests, row
    digests.add(row["digest"])
    layers[row["id"]] = int(row["bytes"])


def size(ids):
    return sum(layers[i] for i in ids)


images = {}
for row in rows("box-images.tsv"):
    key = row["image"], row["arch"]
    assert key not in images and re.fullmatch("sha256:[a-f0-9]{64}", row["manifest"]), key
    images[key] = row["layer_ids"].split(",")
    assert size(images[key]) == int(row["hub_bytes"]), key
assert len(images) == 56 and set(layers) == set().union(*images.values())

# Column order in the case study is plain, DinD for each architecture.
table = set()
for line in text.splitlines():
    if line.startswith("| box"):
        name, _, *cells = (cell.strip() for cell in line.strip("|").split("|"))
        assert name not in table, name
        table.add(name)
        expected = []
        for arch in ("amd64", "arm64"):
            plain = images[name, arch]
            dind = images[name + "-dind", arch]
            assert dind[:len(plain)] == plain, (name, arch)
            expected.extend(f"{size(ids)/gib:.3f}" for ids in (plain, dind))
        assert cells == expected, (name, cells, expected)
assert len(table) == 14

savings = []
for arch in ("amd64", "arm64"):
    union = set().union(*(images["box-" + lang, arch] for lang in ("python", "go", "rust")))
    full = size(set(images["box", arch]))
    assert f"{size(union)/gib:.3f} GiB on {arch}" in text
    savings.append(f"{1-size(union)/full:.0%}")
    print(f"{arch}: three images need {size(union):,} unique bytes ({savings[-1]} less than full)")
assert " and ".join(savings) + " less" in text

assets = {a["name"]: a for a in json.loads((data / "t3os-release.json").read_text())["assets"]}
packages = (data / "t3os-packages.txt").read_bytes()
assert "sha256:" + hashlib.sha256(packages).hexdigest() == assets["t3os-packages.txt"]["digest"]
assert f"{len(packages.splitlines())} t3os package records" in text
iso = int(re.search(r"Content-Length: (\d+)", (data / "ubuntu-iso.txt").read_text()).group(1))
total = iso + assets["t3os.tar.gz"]["size"] + assets["t3os-packages.squashfs"]["size"]
assert f"{total:,} bytes ({total/gib:.3f} GiB)" in text
log = (data / "t3os-install.txt").read_text()
sectors = int(re.search(r"ISO image produced: (\d+) sectors", log).group(1))
assert f"{sectors:,} sectors" in text and f"About {sectors*2048/gib:.3f} GiB" in text
used = [float(line.split()[3].rstrip("G")) for line in log.splitlines() if "/dev/mapper/" in line]
assert len(used) == 3 and f"About {sum(used):.1f} GiB used" in text

for path in (study, data / "README.md"):
    for link in re.findall(r"\]\(([^)]+)\)", path.read_text(encoding="utf-8")):
        if "://" not in link:
            assert (path.parent / link.split("#")[0]).exists(), (path, link)
print("Verified 56 platform sizes, t3os package digest, setup bytes and local links.")
PY
