#!/usr/bin/env bash
# Harness for Contextual Launcher (Omarchy).
#
#   tests/run.sh
#
# Three gates, all headless:
#   1. qmllint over every shipped QML file (0 warnings, 0 errors);
#   2. a static guard for the theme invariant (no literal colours in the UI);
#   3. the QML test suite in the Qt 6 engine the plugin itself uses.
#
# Needs qt6-declarative tools: `qmltestrunner` / `qmllint` from /usr/lib/qt6/bin
# on Arch, or on PATH elsewhere.
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
plugin="$root/contextual-launcher"

find_tool() {
    local name="$1"
    local override="$2"
    if [ -n "${override}" ] && [ -x "${override}" ]; then
        printf '%s' "${override}"
        return 0
    fi
    # Qt 6 ships its tools outside PATH on Arch; /usr/bin/qmltestrunner is Qt 5
    # and silently runs nothing here.
    if [ -x "/usr/lib/qt6/bin/$name" ]; then
        printf '%s' "/usr/lib/qt6/bin/$name"
        return 0
    fi
    if command -v "${name}6" >/dev/null 2>&1; then
        command -v "${name}6"
        return 0
    fi
    if command -v "$name" >/dev/null 2>&1; then
        command -v "$name"
        return 0
    fi
    return 1
}

runner="$(find_tool qmltestrunner "${QMLTESTRUNNER:-}")" || {
    echo "Qt 6 qmltestrunner not found (install qt6-declarative)" >&2
    exit 127
}
linter="$(find_tool qmllint "${QMLLINT:-}")" || {
    echo "Qt 6 qmllint not found (install qt6-declarative)" >&2
    exit 127
}

export QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-offscreen}"

failed=0

# ---- 1. lint ---------------------------------------------------------------
echo "== qmllint =="
for file in "$plugin"/*.qml; do
    report="$("$linter" "$file" 2>&1)"
    problems="$(printf '%s' "$report" | grep -cE '^(Warning|Error):')"
    if [ "$problems" -ne 0 ]; then
        printf '%s\n' "$report"
        echo "lint: FAILED $file" >&2
        failed=1
    else
        echo "ok   $(basename "$file")"
    fi
done

# ---- 2. theme invariant ----------------------------------------------------
# Invariant 12: colours live in Theme.qml only. A literal colour in an entry is
# a bug even though the engine happily renders it.
echo "== theme tokens =="
colours="$(grep -nE '"#[0-9a-fA-F]{3,8}"' \
    "$plugin/overlay.qml" "$plugin/panel.qml" "$plugin/bar-widget.qml" 2>/dev/null)"
if [ -n "$colours" ]; then
    printf '%s\n' "$colours"
    echo "theme: FAILED literal colour in an entry; use Theme.qml" >&2
    failed=1
else
    echo "ok   no literal colours outside Theme.qml"
fi

# ---- 3. tests --------------------------------------------------------------
echo "== tests =="
output="$("$runner" -input "$here" 2>&1)" || true
printf '%s\n' "$output"

# qmltestrunner exits 0 even when a test fails, so the verdict is parsed.
if ! printf '%s' "$output" | grep -qE '^Totals: .* 0 failed'; then
    failed=1
fi

if [ "$failed" -ne 0 ]; then
    echo "harness: FAILED" >&2
    exit 1
fi
echo "harness: OK"