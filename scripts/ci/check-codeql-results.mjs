#!/usr/bin/env node
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
// Adapted from link-foundation/js-ai-driven-development-pipeline-template
// scripts/check-codeql-results.mjs (ad2664e). Box has no accepted findings.

// Quote newlines and escape modern and legacy workflow command delimiters.
const quote = (value) =>
  JSON.stringify(String(value))
    .replaceAll('::', '\\u003a\\u003a')
    .replaceAll('##[', '##\\u005b');

function reportsIn(directory) {
  return readdirSync(directory, { withFileTypes: true }).flatMap((entry) => {
    const file = join(directory, entry.name);
    return entry.isDirectory()
      ? reportsIn(file)
      : entry.isFile() && /\.sarif(?:\.json)?$/.test(entry.name)
        ? [file]
        : [];
  });
}

function describeNotification(notification) {
  const descriptor =
    notification?.descriptor?.id ??
    notification?.associatedRule?.id ??
    'unknown diagnostic';
  const locations = Array.isArray(notification?.locations)
    ? notification.locations
        .map((location) => {
          const physical = location?.physicalLocation;
          return `${physical?.artifactLocation?.uri ?? 'unknown location'}:${physical?.region?.startLine ?? '?'}`;
        })
        .join(', ')
    : '';
  return `${descriptor} ${locations}`;
}

function validNotification(notification, message, level) {
  return (
    notification &&
    !Array.isArray(notification) &&
    typeof notification === 'object' &&
    typeof message === 'string' &&
    ['error', 'warning', 'note', 'none'].includes(level)
  );
}

function invocationDiagnostics(invocation, file, runIndex) {
  const failures = [];
  for (const key of [
    'toolExecutionNotifications',
    'toolConfigurationNotifications',
  ]) {
    const notifications = invocation[key];
    if (notifications === undefined) {
      continue;
    }
    if (!Array.isArray(notifications)) {
      failures.push(`${file} run ${runIndex}: malformed ${key}`);
      continue;
    }
    for (const notification of notifications) {
      const level = notification?.level ?? 'warning';
      const message =
        notification?.message?.text ?? notification?.message?.markdown;
      if (!validNotification(notification, message, level)) {
        failures.push(`${file} run ${runIndex}: malformed ${key} notification`);
      } else if (level === 'error' || level === 'warning') {
        failures.push(
          `${file} run ${runIndex}: ${key} ${describeNotification(notification)} [${level}] ${message}`
        );
      }
    }
  }
  return failures;
}

function validInvocations(invocations) {
  return (
    Array.isArray(invocations) &&
    invocations.every((invocation) => invocation?.executionSuccessful === true)
  );
}

function checkRun(run, index, file) {
  const { tool, results, invocations = [] } = run ?? {};
  const name = tool?.driver?.name;
  if (
    typeof name !== 'string' ||
    !name.trim() ||
    !Array.isArray(results) ||
    !validInvocations(invocations)
  ) {
    throw new Error(
      `Invalid results/tool or unsuccessful invocation in run ${index}`
    );
  }
  return [
    ...invocations.flatMap((invocation) =>
      invocationDiagnostics(invocation, file, index)
    ),
    ...results.map((finding) =>
      `${file} run ${index}: ${finding?.ruleId ?? "unknown rule"} ${finding?.message?.text ?? "CodeQL finding"}`
    ),
  ];
}

function checkReport(file) {
  const report = JSON.parse(readFileSync(file, 'utf8'));
  if (
    report?.version !== '2.1.0' ||
    !Array.isArray(report.runs) ||
    !report.runs.length
  ) {
    throw new Error('Invalid SARIF version or missing runs');
  }
  return report.runs.flatMap((run, index) => {
    try {
      return checkRun(run, index, file);
    } catch (error) {
      return [`${file}: ${error.message}`];
    }
  });
}

function checkInterpreter(directory, failures) {
  const logs = join(directory, 'interpreter');
  try {
    const evidenceFiles = readdirSync(logs).filter((name) =>
      name.endsWith('.log')
    );
    if (!evidenceFiles.length) {
      failures.push('Missing CodeQL interpreter logs');
    }
    for (const name of evidenceFiles) {
      const content = readFileSync(join(logs, name), 'utf8');
      if (!content.trim() || /\b(?:ERROR|FATAL)\b/.test(content)) {
        failures.push(`Empty or failed CodeQL interpreter log: ${name}`);
      }
    }
  } catch (error) {
    failures.push(error.message);
  }
}

function checkCodeqlResults(directory) {
  const files = reportsIn(directory);
  if (!files.length) {
    throw new Error(`Missing CodeQL SARIF reports: ${directory}`);
  }
  const failures = [];
  checkInterpreter(directory, failures);
  for (const file of files) {
    try {
      failures.push(...checkReport(file));
    } catch (error) {
      failures.push(`${file}: ${error.message}`);
    }
  }
  for (const failure of failures) {
    console.error(quote(failure));
  }
  if (failures.length) {
    throw new Error(
      `CodeQL result gate rejected ${failures.length} finding(s) or report error(s)`
    );
  }
  return files.length;
}

try {
  const count = checkCodeqlResults(process.argv[2]);
  console.log(`CodeQL result gate: ${count} clean report(s)`);
} catch (error) {
  console.error(quote(error.message));
  process.exitCode = 1;
}
