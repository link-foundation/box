#!/usr/bin/env node

/**
 * Fails when a job in a workflow is missing from that workflow's terminal
 * status gate, i.e. when its failure or cancellation cannot turn the run red.
 *
 * A gate job runs `if: !cancelled()`, `needs:` every other job in the workflow, and
 * runs scripts/ci/check-pipeline-status.sh over `toJSON(needs)`. Its `needs`
 * list is hand-maintained, so a job added later and left out of it can fail
 * while the gate reports success — the gate would then be a check that cannot
 * fail, which is the defect class issue #121 is about. This script derives the
 * requirement from the workflow text itself, so the gate cannot drift from the
 * job list it is supposed to cover.
 *
 * Ported from the reference pipeline template's
 * scripts/check-status-gate-covers-all-jobs.mjs, using Psych to parse YAML. Several
 * gate names are accepted, because this repository's five reusable release
 * workflows already named their terminal job `status` and it is referenced by
 * `jobs.status.outputs.*` in the calling workflow.
 *
 * Usage:
 *   node scripts/ci/check-status-gate-covers-all-jobs.mjs <workflow.yml>...
 *   node scripts/ci/check-status-gate-covers-all-jobs.mjs --gate a --gate b <workflow.yml>...
 *
 * Exit codes:
 *   0 = every workflow has a gate and every gate covers every other job
 *   1 = a gate has a hole: some job's result cannot fail the run
 *   2 = the check could not run (no gate job, unreadable file, bad usage)
 */

import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';

const DEFAULT_GATE_NAMES = ['pipeline-status', 'status', 'docker-build-test'];

// Use the same offline YAML parser as check-workflow-yaml.sh. Walk syntax
// nodes so plain job IDs such as "on" retain their spelling under YAML 1.1.
// Do not evaluate object tags or expand aliases in untrusted workflows.
function readWorkflow(file) {
  const parser = `
    def mapping(node)
      raise "expected YAML mapping" unless node.is_a?(Psych::Nodes::Mapping)
      node.children.each_slice(2).to_h { |key, value| [key.value, value] }
    end
    def names(node)
      case node
      when nil then []
      when Psych::Nodes::Sequence then node.children.map(&:value)
      when Psych::Nodes::Scalar then [node.value]
      else raise "expected scalar or sequence"
      end
    end
    workflow = mapping(Psych.parse(STDIN.read).root)
    event = workflow["on"]
    triggers = event.is_a?(Psych::Nodes::Mapping) ? mapping(event).keys : names(event)
    jobs = mapping(workflow.fetch("jobs")).transform_values { |job| names(mapping(job)["needs"]) }
    puts JSON.generate([triggers, jobs])
  `;
  return JSON.parse(execFileSync('ruby', ['-rpsych', '-rjson', '-e', parser], {
    input: readFileSync(file),
    stdio: ['pipe', 'pipe', 'pipe'],
  }));
}

function main() {
  const args = process.argv.slice(2);
  const gateNames = [];
  const files = [];

  for (let index = 0; index < args.length; index++) {
    if (args[index] === '--gate') {
      const name = args[++index];

      if (!name) {
        console.error('::error::--gate requires a job name');
        process.exit(2);
      }

      gateNames.push(name);
      continue;
    }

    files.push(args[index]);
  }

  const gates = gateNames.length > 0 ? gateNames : DEFAULT_GATE_NAMES;

  if (files.length === 0) {
    console.error(
      'Usage: node scripts/ci/check-status-gate-covers-all-jobs.mjs [--gate <name>]... <workflow.yml>...'
    );
    process.exit(2);
  }

  let holes = false;
  let broken = false;

  for (const file of files) {
    let triggers, dependencies;
    try {
      [triggers, dependencies] = readWorkflow(file);
    } catch (error) {
      console.error(
        `::error file=${file}::cannot read workflow: ${error.code || 'invalid YAML or job structure'}`
      );
      broken = true;
      continue;
    }

    const jobs = Object.keys(dependencies);

    if (jobs.length === 0) {
      console.error(`::error file=${file}::no jobs found`);
      broken = true;
      continue;
    }

    const gateName = gates.find((name) => jobs.includes(name));

    if (!gateName) {
      if (triggers.length === 1 && triggers[0] === 'workflow_call') {
        console.log(
          `${file}: no gate needed; a workflow_call file reports through the job that calls it.`
        );
        continue;
      }

      console.error(
        `::error file=${file}::no terminal status gate: expected a job named ${gates
          .map((name) => `'${name}'`)
          .join(' or ')}`
      );
      broken = true;
      continue;
    }

    const neededJobs = dependencies[gateName];
    const missingJobs = jobs.filter(
      (job) => job !== gateName && !neededJobs.includes(job)
    );

    if (missingJobs.length > 0) {
      holes = true;

      for (const job of missingJobs) {
        console.error(
          `::error file=${file}::job '${job}' is not in ${gateName}.needs; its result cannot fail the run`
        );
      }

      continue;
    }

    console.log(
      `${file}: ${gateName} covers all ${jobs.length - 1} other job(s).`
    );
  }

  // Exit 1 ("the gate has a hole") and exit 2 ("the gate is missing or the
  // check could not run") name different fixes; a hole wins when both appear
  // because the holes are the actionable findings.
  if (holes) {
    process.exit(1);
  }

  if (broken) {
    process.exit(2);
  }

  process.exit(0);
}

main();
