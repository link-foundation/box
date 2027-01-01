#!/usr/bin/env bash
# A later push to main must not change the source of an in-flight release.
set -euo pipefail
cd "$(dirname "$0")/.."
ruby -ryaml <<'RUBY'
def jobs(path)
  YAML.safe_load_file(path).fetch("jobs")
end

def checkout(job)
  job.fetch("steps").find { |step| step["uses"]&.start_with?("actions/checkout@") }
end

caller = jobs(".github/workflows/release.yml")
%w[apply-changesets version-bump].each do |name|
  writer = caller.fetch(name)
  step = writer.fetch("steps").last
  run = step.fetch("run")
  push = run.index(name == "version-bump" ? "git-push-with-retry.sh origin" : "./scripts/release/apply-changesets.sh")
  capture = run.index("git rev-parse HEAD")
  abort "#{name} must export its commit after push and rebase" unless
    push && capture && capture > push &&
    writer.dig("outputs", "source-sha") == "${{ steps.#{step.fetch("id")}.outputs.source_sha }}"
end

detect = caller.fetch("detect-changes")
expected = "${{ needs.apply-changesets.outputs.source-sha || needs.version-bump.outputs.source-sha || github.sha }}"
abort "change detection must select the version writer or event SHA" unless
  checkout(detect).dig("with", "ref") == expected &&
  detect.dig("outputs", "source-sha") == "${{ steps.source.outputs.commit }}" &&
  checkout(detect)["id"] == "source" &&
  detect.fetch("steps").none? { |s| s["run"]&.match?(/git (checkout|pull)/) }

Dir[".github/workflows/release-*.yml"].each do |file|
  jobs(file).each do |name, job|
    next unless (step = checkout(job))
    abort "#{file}: #{name} can use a different commit" unless
      step.dig("with", "ref") == "${{ fromJSON(inputs.changes)['source-sha'] }}"
  end
end
release = caller.fetch("create-release")
sha = "${{ needs.detect-changes.outputs.source-sha }}"
publish = release.fetch("steps").find { |s| s["run"]&.include?("gh release create") }
abort "release checkout or tag can follow a later push to main" unless
  checkout(release).dig("with", "ref") == sha &&
  publish.dig("env", "RELEASE_SHA") == sha &&
  publish.fetch("run").lines.any? { |line| line.include?("gh release create") && line.include?('--target "$RELEASE_SHA"') }
puts "All release checkouts and new tags use the selected commit."
RUBY
