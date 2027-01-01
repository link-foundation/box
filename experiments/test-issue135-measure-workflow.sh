#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

ruby -ryaml - <<'RUBY'
workflow = YAML.load_file('.github/workflows/measure-disk-space.yml')
job = workflow.fetch('jobs').fetch('measure-disk-space')
abort 'measurement must wait for the fast checks' unless job.fetch('needs') == 'validate'
steps = job.fetch('steps')
named = steps.to_h { |step| [step['name'], step] }
measure = named.fetch('Run disk space measurement').fetch('run')
abort 'measurement must write and check fresh output' unless measure.include?('--json-output measurement.json') && measure.include?('[ -s measurement.json ]')
validate = named.fetch('Validate measurements')
update = named.fetch('Update README with component sizes')
publish = named.fetch('Commit and push changes')
abort 'validate the fresh result before updating the README' unless steps.index(validate) < steps.index(update) && validate.fetch('run').end_with?('validate-measurements.py measurement.json')
abort 'publication must be main-only' unless publish.fetch('if').include?("github.ref == 'refs/heads/main'")
abort 'hosted measurement must remove runner-owned Homebrew' unless named.fetch('Free up disk space').fetch('run').include?('sudo rm -rf /home/linuxbrew/.linuxbrew')
puts 'Measurement workflow ordering, output isolation, and publication guard passed.'

%w[
  scripts/measure-disk-space.sh
  scripts/ubuntu-24-server-install.sh
  ubuntu/24.04/full-box/install.sh
  ubuntu/24.04/rocq/install.sh
].each do |file|
  source = File.read(file)
  abort "#{file} must install the published Rocq package" unless source.include?('opam install rocq-prover -y')
  abort "#{file} still tries to pin a local Rocq directory" if source.include?('opam pin add rocq-prover')
end
puts 'All Rocq installers use the published opam package.'
RUBY

python3 - <<'PYTHON'
import json
from pathlib import Path
import subprocess
import tempfile

validator = ['python3', 'scripts/ci/validate-measurements.py']
document = json.loads(Path('data/disk-space-measurements.json').read_text())

with tempfile.TemporaryDirectory() as directory:
    path = Path(directory, 'measurement.json')
    for total, sizes, expected in (
        (1000, [100] * 10, None),
        (float('nan'), [100] * 10, 'total_size_mb must be a finite number'),
        (1000, [float('inf')] + [100] * 9, 'components[0].size_mb must be a finite number'),
        (1000, [0] * 10, 'components must add up to a positive finite size'),
    ):
        document['total_size_mb'] = total
        document['components'] = [
            {'name': str(i), 'category': 'test', 'size_mb': size}
            for i, size in enumerate(sizes)
        ]
        path.write_text(json.dumps(document))
        check = subprocess.run([*validator, path], capture_output=True, text=True)
        if expected is None:
            assert check.returncode == 0, check.stdout + check.stderr
        else:
            assert check.returncode == 1 and expected in check.stdout, check.stdout + check.stderr

print('Measurement validator accepts finite data and rejects non-finite or all-zero results.')
PYTHON

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

for installer in scripts/ubuntu-24-server-install.sh ubuntu/24.04/{full-box,rocq}/install.sh; do
  sed -n '/^if ! { { command_exists rocq && rocq -v; }/,/^fi$/p' "$installer" >"$work/rocq-check.sh"
  [[ -s "$work/rocq-check.sh" ]]
  if (
    command_exists() { return 1; }
    log_warning() { :; }
    log_error() { :; }
    # shellcheck source=/dev/null
    source "$work/rocq-check.sh"
  ); then
    echo "$installer passed with no prover executable" >&2
    exit 1
  fi
  (
    command_exists() { [[ "$1" == rocq || "$1" == coqc ]]; }
    rocq() { return 1; }
    coqc() { [[ "$1" == --version ]]; }
    # shellcheck source=/dev/null
    source "$work/rocq-check.sh"
  )
done
echo 'Rocq installers reject missing provers and accept a working Coq fallback.'

bash scripts/ci/extract-quoted-heredoc.sh scripts/measure-disk-space.sh EOF_BOX >"$work/generated.sh"
sed -n '/^measure_install() {/,/^}/p; /^install_php() {/,/^}/p; /^install_swift() {/,/^}/p; /^install_lean() {/,/^}/p' "$work/generated.sh" >"$work/functions.sh"
# shellcheck source=/dev/null
source "$work/functions.sh"

export HOME="$work/home"
log_debug() { :; }
log_info() { :; }
log_warning() { :; }
cleanup_for_measurement() { :; }
get_disk_usage_bytes() { printf '0\n'; }
add_measurement() { printf '%s %s\n' "$3" "$4" >>"$work/results"; }
brew() { return 19; }

measurement_failed=0
measure_install PHP Runtime install_php
[[ "$measurement_failed" -eq 1 ]]
[[ "$(cat "$work/results")" == "0 0" ]]
echo 'A failed PHP installation leaves a partial result and sets the failure status.'

package=swift-6.3.3-RELEASE-ubuntu24.04
mkdir -p "$work/$package/usr/bin"
printf '#!/bin/sh\nprintf "Swift fixture\\n"\n' >"$work/$package/usr/bin/swift"
chmod +x "$work/$package/usr/bin/swift"
tar -czf "$work/swift.tar.gz" -C "$work" "$package"
uname() { printf 'x86_64\n'; }
remote_file_exists() { [[ "$1" == */"$package.tar.gz" ]]; }
curl() {
  case "$*" in
    *"$package.tar.gz") cat "$work/swift.tar.gz" ;;
    *elan-init.sh*) printf ':\n' ;;
    *) return 22 ;;
  esac
}
[[ "$(SWIFT_CANDIDATES='99.9.9 6.3.3' install_swift)" == 'Swift fixture' ]]
if SWIFT_CANDIDATES='99.9.9' install_swift; then
  echo 'missing Swift tarball passed measurement' >&2
  exit 1
fi
echo 'Swift uses the parent candidates and fails if a matching tarball is missing.'

elan() { [[ "$*" == 'toolchain install stable' ]] && touch "$work/lean-installed"; }
lean() { [[ "$1" == --version && -f "$work/lean-installed" ]]; }
install_lean
echo 'Lean installs the toolchain before reading its version.'

# A stale env file must not turn a failed Rust installation into a pass.
sed -n '/^install_rust() {/,/^# --- SDKMAN/p' "$work/generated.sh" >"$work/rust.sh"
mkdir -p "$HOME/.cargo/bin"
printf ':\n' >"$HOME/.cargo/env"
measurement_failed=0
# shellcheck source=/dev/null
source "$work/rust.sh"
[[ "$measurement_failed" == 1 && "$(tail -1 "$work/results")" == '0 0' ]]
echo 'A failed Rust installation leaves partial data and fails measurement.'

# Reuse a working installation, even when the installer is unavailable.
printf '#!/bin/sh\necho "$*" >>"%s/rustup.log"\n' "$work" >"$HOME/.cargo/bin/rustup"
chmod +x "$HOME/.cargo/bin/rustup"
measurement_failed=0
# shellcheck source=/dev/null
source "$work/rust.sh"
[[ "$measurement_failed" == 0 ]]
grep -qF 'run stable rustc --version' "$work/rustup.log"
echo 'An existing rustup installation is refreshed and verified.'

grep -qF 'run-with-commands-stopped.sh git pull --rebase origin main' .github/workflows/measure-disk-space.yml

# A failed run can have a plausible total and 26 successful components (#154).
# Exercise the writer and every consumer, keeping legacy data readable.
sed -n '/^init_json_output() {/,/^# Add component/p; /^finalize_json_output() {/,/^}/p' scripts/measure-disk-space.sh >"$work/writer"
# shellcheck source=/dev/null
source "$work/writer"
log_success() { :; }
JSON_OUTPUT_FILE="$work/partial.json"
init_json_output
python3 - "$JSON_OUTPUT_FILE" <<'PYTHON'
import json, sys
from pathlib import Path
path = Path(sys.argv[1])
data = json.loads(path.read_text())
assert data.get("complete") is False, data
data["components"] = json.loads(Path("data/disk-space-measurements.json").read_text())["components"]
path.write_text(json.dumps(data))
PYTHON
echo unchanged >"$work/README.md"
finalize_json_output 12899 1
if python3 scripts/ci/validate-measurements.py "$JSON_OUTPUT_FILE" >"$work/validation"; then exit 1; fi
grep -q 'incomplete' "$work/validation"
python3 scripts/ci/summarize-measurements.py "$JSON_OUTPUT_FILE" >"$work/summary"
grep -q 'Partial' "$work/summary"
if bash scripts/update-readme-sizes.sh --json-file "$JSON_OUTPUT_FILE" --readme-file "$work/README.md" >"$work/renderer" 2>&1; then exit 1; fi
[[ $(cat "$work/README.md") == unchanged ]]
finalize_json_output 12899 0
python3 scripts/ci/validate-measurements.py "$JSON_OUTPUT_FILE"
bash scripts/update-readme-sizes.sh --json-file "$JSON_OUTPUT_FILE" --readme-file "$work/README.md"
grep -q '12899' "$work/README.md"
echo 'Only completed measurements can be published, including legitimate zero deltas.'
