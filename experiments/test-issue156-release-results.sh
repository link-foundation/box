#!/usr/bin/env bash
# Replay the release status step, including the failed preflight in run 53197718732.
set -euo pipefail
cd "$(dirname "$0")/.."
ruby -ryaml -rjson -ropen3 <<'RUBY'
jobs = YAML.safe_load_file('.github/workflows/release.yml').fetch('jobs')
gate = jobs.fetch('pipeline-status')
step = gate.fetch('steps').last
families = %w[js essentials languages full dind]
legs = %w[amd64-result arm64-result manifest-result]
needs = gate.fetch('needs').to_h { |name| [name, {'result' => 'skipped', 'outputs' => {}}] }
def succeed(needs, *names)
  names.each { |name| needs.fetch(name)['result'] = 'success' }
end

def check(step, needs, label, event: 'push', mode: '', error: nil)
  required = if event == 'pull_request'
               'cancel-superseded version-check changeset-check detect-changes pr-tests'
             elsif mode == 'build-only'
               'detect-changes pr-tests'
             else
               'preflight'
             end
  env = {'NEEDS_JSON' => JSON.generate(needs), 'REQUIRED_JOBS' => required,
         'GITHUB_EVENT_NAME' => event, 'RELEASE_MODE' => mode}
  output, status = Open3.capture2e(env, 'bash', '-eo', 'pipefail', '-c', step.fetch('run'))
  ok = error ? !status.success? && output.include?(error) : status.success?
  abort "FAIL: #{label}\n#{output}" unless ok
  abort "Misleading secondary failure\n#{output}" if output.include?('Required jobs did not run') && error == 'Failing jobs: preflight'
  puts "PASS: #{label}"
end

needs['preflight']['result'] = 'failure'
# Before the fix, detection ran even when preflight blocked the version writer.
succeed(needs, 'detect-changes')
needs['detect-changes']['outputs']['should-build'] = 'true'
check(step, needs, 'original downstream skips', error: 'Failing jobs: preflight')
needs['detect-changes'] = {'result' => 'skipped', 'outputs' => {}}
check(step, needs, 'only the preflight failed', error: 'Failing jobs: preflight')
succeed(needs, 'preflight')
check(step, needs, 'preflight dispatch stops here', event: 'workflow_dispatch', mode: 'preflight-only')
check(step, needs, 'push needs changeset processing', error: 'apply-changesets')
succeed(needs, 'apply-changesets', 'detect-changes', 'create-release')
check(step, needs, 'missing build decision', error: 'should-build')
flags = needs['detect-changes']['outputs']
flags['should-build'] = 'false'
check(step, needs, 'no selected images')
flags['should-build'] = 'true'
%w[version js common scripts essentials].each { |key| flags["#{key}-changed"] = 'false' }
succeed(needs, *families)
families.each do |name|
  needs[name]['outputs'] = legs.to_h { |leg| [leg, %w[js essentials].include?(name) ? 'skipped' : 'success'] }
end
check(step, needs, 'only unselected base families skipped')
flags['scripts-changed'] = 'true'
check(step, needs, 'scripts select essentials', error: 'essentials')
flags['version-changed'] = 'true'
families.each { |name| needs[name]['outputs'].transform_values! { 'success' } }
check(step, needs, 'all selected builds and manifests succeeded')
families.product(legs).each do |name, leg|
  needs[name]['outputs'][leg] = 'skipped'
  check(step, needs, "reject skipped #{name} #{leg}", error: "#{name}.#{leg}")
  needs[name]['outputs'][leg] = 'success'
end
needs['full']['outputs'].delete('manifest-result')
check(step, needs, 'missing manifest evidence', error: 'full.manifest-result')
needs['full']['outputs']['manifest-result'] = 'success'
needs['apply-changesets']['result'] = 'skipped'
check(step, needs, 'manual release', event: 'workflow_dispatch', mode: 'release-only')
check(step, needs, 'missing manual bump', event: 'workflow_dispatch', mode: 'bump-and-release', error: 'version-bump')
needs.each_value { |job| job['result'] = 'skipped' }
succeed(needs, 'pr-tests', 'detect-changes', 'cancel-superseded', 'version-check', 'changeset-check')
pr = needs['pr-tests']['outputs']
pr['policy-result'] = 'success'
check(step, needs, 'missing PR build aggregate', event: 'pull_request', error: 'build-result')
pr['build-result'] = 'success'
check(step, needs, 'manual build', event: 'workflow_dispatch', mode: 'build-only')
flags['should-build'] = 'false'
pr.clear
check(step, needs, 'missing draft policy', event: 'pull_request', error: 'policy-result')
pr['policy-result'] = 'success'
check(step, needs, 'draft skips image jobs', event: 'pull_request')
abort unless step.dig('env', 'RELEASE_MODE') == '${{ inputs.release_mode }}'
abort unless step.dig('env', 'REQUIRED_JOBS').include?("|| 'preflight'") &&
             !step.dig('env', 'REQUIRED_JOBS').include?('create-release')
abort unless jobs.fetch('detect-changes').fetch('needs').include?('preflight')
RUBY
