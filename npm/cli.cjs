#!/usr/bin/env node
const { spawn } = require('node:child_process');
const { existsSync } = require('node:fs');
const { join } = require('node:path');
const process = require('node:process');

function fail(message) {
  console.error(message);
  process.exit(1);
}

const architecture = { x64: 'amd64', arm64: 'arm64' }[process.arch];
const target = `${process.platform}-${architecture}`;
const executable = join(__dirname, 'bin', target, 'ai-renamer');

if (!existsSync(executable)) {
  fail(`ai-renamer has no bundled executable for ${process.platform}/${process.arch}.`);
}

if (process.platform === 'linux') {
  // The Linux binaries are built on Ubuntu 24.04. musl reports no glibc version.
  const glibc = process.report.getReport().header.glibcVersionRuntime;
  const [major, minor] = (glibc || '0.0').split('.').map(Number);
  if (major < 2 || (major === 2 && minor < 38)) {
    fail(`ai-renamer needs glibc 2.38 or newer (found ${glibc || 'none; musl is not supported'}).\n` +
      'Use a newer distribution such as Ubuntu 24.04 or Debian 13, or build from source.');
  }
}

const child = spawn(executable, process.argv.slice(2), { stdio: 'inherit' });

// Without this, killing the launcher would leave the binary renaming files.
const handlers = {};
for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP']) {
  handlers[signal] = () => child.kill(signal);
  process.on(signal, handlers[signal]);
}

child.on('error', (error) => fail(`Could not start ai-renamer: ${error.message}`));
child.on('exit', (code, signal) => {
  for (const [name, handler] of Object.entries(handlers)) process.off(name, handler);
  if (signal) process.kill(process.pid, signal);
  else process.exitCode = code;
});
