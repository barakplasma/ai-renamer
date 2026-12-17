#!/usr/bin/env bash
# Signals sent to the npm launcher must reach the native binary.
set -euo pipefail
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cp npm/cli.cjs "$dir/"
mkdir -p "$dir/bin/linux-amd64"
cat > "$dir/bin/linux-amd64/ai-renamer" <<'STUB'
#!/bin/sh
echo $$ > "$1"
exec sleep 30
STUB
chmod +x "$dir/bin/linux-amd64/ai-renamer"

for signal in TERM HUP; do
  rm -f "$dir/pid"
  node "$dir/cli.cjs" "$dir/pid" & launcher=$!
  for _ in $(seq 50); do [[ -s "$dir/pid" ]] && break; sleep 0.1; done
  child=$(<"$dir/pid")
  kill -s "$signal" "$launcher"
  wait "$launcher" || true
  if kill -0 "$child" 2>/dev/null; then
    kill "$child"
    echo "FAIL: binary survived SIG$signal sent to the launcher" >&2
    exit 1
  fi
  echo "ok: SIG$signal reached the binary"
done
