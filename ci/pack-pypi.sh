#!/usr/bin/env bash
# Builds the PyPI wheels from the release archives in dist/ and installs the
# linux-amd64 one into a fresh virtual environment to check that it runs.
set -euo pipefail

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
tar -xOzf dist/ai-renamer-linux-amd64.tar.gz ai-renamer > "$work/ai-renamer"
chmod +x "$work/ai-renamer"
version_output=$("$work/ai-renamer" --version)
version=${version_output#ai-renamer }
if [[ "${GITHUB_REF:-}" == refs/tags/v* && "$GITHUB_REF" != "refs/tags/v$version" ]]; then
  printf 'Tag %s does not match binary version %s\n' "$GITHUB_REF" "$version" >&2
  exit 1
fi

rm -rf dist/pypi
python3 ci/build-wheels.py "$version"
if [[ "${GITHUB_REF:-}" == refs/tags/v* ]]; then
  targets=(${RELEASE_TARGETS:-linux-amd64 linux-arm64 darwin-amd64 darwin-arm64})
  test "$(ls dist/pypi/*.whl | wc -l)" -eq "${#targets[@]}"
fi

python3 -m venv "$work/venv"
"$work/venv/bin/pip" install --quiet --no-index dist/pypi/*manylinux*x86_64.whl
test "$("$work/venv/bin/ai-renamer" --version)" = "$version_output"
