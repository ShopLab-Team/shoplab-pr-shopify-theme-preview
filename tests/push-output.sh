#!/bin/bash
# Checks that theme push results are read from both Shopify CLI 4 and CLI 5 output,
# using a fake `shopify` CLI that prints each version's format.
set -e

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# Fake CLI: `theme push` prints the fixture named by $FIXTURE; `theme delete` logs the deleted id.
mkdir -p "$WORK/bin" "$WORK/theme"
cat > "$WORK/bin/shopify" <<'EOF'
#!/bin/bash
case "$2" in
  push) cat "$FIXTURE_STDERR" >&2 2>/dev/null; cat "$FIXTURE_STDOUT"; exit "${FIXTURE_STATUS:-0}" ;;
  delete) while [ $# -gt 0 ]; do [ "$1" = "--theme" ] && echo "$2" >> "$DELETED_LOG"; shift; done ;;
esac
EOF
chmod +x "$WORK/bin/shopify"
export PATH="$WORK/bin:$PATH" THEME_ROOT="$WORK/theme" DELETED_LOG="$WORK/deleted.log"

cat > "$WORK/cli5-progress" <<'EOF'
{"type":"progress","timestamp":"2026-12-03T06:45:42Z","status":"started","operation":"f84c","message":"Uploading files to remote theme [0%]"}
{"type":"progress","timestamp":"2026-12-03T06:46:06Z","status":"completed","operation":"dc17","message":"Theme upload complete","current":1,"total":1}
EOF
cat > "$WORK/cli5-success" <<'EOF'
{
  "status": "success",
  "changed": true,
  "theme": {
    "id": "202968007040",
    "name": "[MNC-1059] Show free shipping from discount codes",
    "role": "unpublished"
  },
  "issues": []
}
EOF
cat > "$WORK/cli5-partial" <<'EOF'
{
  "status": "partial",
  "changed": true,
  "theme": {
    "id": "202965221760",
    "name": "[MNC-1059] Show free shipping from discount codes",
    "role": "unpublished"
  },
  "issues": [
    {
      "filePath": "/home/runner/_work/maniko-nails/maniko-nails/dist/config/settings_data.json",
      "message": "Invalid value for type in block '53bead50'."
    }
  ]
}
EOF
echo '{"theme":{"id":123456,"name":"PR-1","role":"unpublished"}}' > "$WORK/cli4-success"
echo '{"theme":{"id":123457,"name":"PR-1","role":"unpublished","errors":{"config/settings_data.json":["Invalid block"]}}}' > "$WORK/cli4-errors"
: > "$WORK/empty"

source "$ROOT/scripts/lib/theme.sh"

fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (expected: $3, got: $2)"; fail=1; fi; }

create() { # <stdout fixture> <stderr fixture>
  export FIXTURE_STDOUT="$WORK/$1" FIXTURE_STDERR="$WORK/$2"
  : > "$DELETED_LOG"
  if create_theme_with_retry "PR-1" > /dev/null 2>&1; then echo "created:$CREATED_THEME_ID"; else echo "failed"; fi
}

check "CLI 5 create success" "$(create cli5-success cli5-progress)" "created:202968007040"
check "CLI 5 create with issues fails" "$(create cli5-partial cli5-progress)" "failed"
check "CLI 5 create with issues deletes the theme" "$(create cli5-partial cli5-progress >/dev/null; cat "$DELETED_LOG")" "202965221760"
check "CLI 4 create success" "$(create cli4-success empty)" "created:123456"
check "CLI 4 create with errors fails" "$(create cli4-errors empty)" "failed"

check "CLI 5 issues are listed" \
  "$(extract_json_value "$(cat "$WORK/cli5-partial")" format_errors)" \
  "• config/settings_data.json: Invalid value for type in block '53bead50'."

update() { # <stdout fixture> <stderr fixture>
  export FIXTURE_STDOUT="$WORK/$1" FIXTURE_STDERR="$WORK/$2"
  if upload_theme "202968007040" false > /dev/null 2>&1; then echo "updated"; else echo "failed"; fi
}

check "CLI 5 update success" "$(update cli5-success cli5-progress)" "updated"
check "CLI 5 update with issues fails" "$(update cli5-partial cli5-progress)" "failed"
check "CLI 4 update success" "$(update cli4-success empty)" "updated"

exit $fail
