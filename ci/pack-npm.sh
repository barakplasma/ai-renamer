#!/usr/bin/env bash
set -euo pipefail

bash ci/test-npm-signals.sh

package_dir=$(mktemp -d)
trap 'rm -rf "$package_dir"' EXIT
cp npm/package.json npm/cli.cjs README.md LICENSE "$package_dir/"

for archive in dist/ai-renamer-*.tar.gz; do
  target=${archive#dist/ai-renamer-}
  target=${target%.tar.gz}
  executable="$package_dir/bin/$target/ai-renamer"
  mkdir -p "$(dirname "$executable")"
  tar -xOzf "$archive" ai-renamer > "$executable"
  chmod +x "$executable"
done

version_output=$("$package_dir/bin/linux-amd64/ai-renamer" --version)
version=${version_output#ai-renamer }
if [[ "${GITHUB_REF:-}" == refs/tags/v* ]]; then
  if [[ "$GITHUB_REF" != "refs/tags/v$version" ]]; then
    printf 'Tag %s does not match binary version %s\n' "$GITHUB_REF" "$version" >&2
    exit 1
  fi
  printf '\n## Corresponding source for this npm release\n\nhttps://github.com/barakplasma/ai-renamer/archive/refs/tags/v%s.tar.gz\n' "$version" >> "$package_dir/README.md"
  for target in ${RELEASE_TARGETS:-linux-amd64 linux-arm64 darwin-amd64 darwin-arm64}; do
    test -x "$package_dir/bin/$target/ai-renamer"
  done
fi

mkdir -p dist/npm
npm pkg set "version=$version" --prefix "$package_dir"
tarball=$(npm pack "$package_dir" --pack-destination dist/npm --quiet)
npm install --global --offline --ignore-scripts --prefix "$package_dir/smoke" "dist/npm/$tarball"
test "$("$package_dir/smoke/bin/ai-renamer" --version)" = "$version_output"
