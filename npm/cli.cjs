#!/usr/bin/env node
const { spawnSync } = require('node:child_process');
const { existsSync } = require('node:fs');
const { join } = require('node:path');
const process = require('node:process');

const architecture = { x64: 'amd64', arm64: 'arm64' }[process.arch];
const target = `${process.platform}-${architecture}`;
const executable = join(__dirname, 'bin', target, 'ai-renamer');

if (!existsSync(executable)) {
  console.error(`ai-renamer has no bundled executable for ${process.platform}/${process.arch}.`);
  process.exit(1);
}

const result = spawnSync(executable, process.argv.slice(2), { stdio: 'inherit' });
if (result.error) {
  console.error(`Could not start ai-renamer: ${result.error.message}`);
  process.exit(1);
}
if (result.signal) {
  process.kill(process.pid, result.signal);
} else {
  process.exitCode = result.status;
}
