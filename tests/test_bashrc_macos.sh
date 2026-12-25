#!/usr/bin/env bash
# Deterministic regression test for home/.bashrc on macOS (Darwin):
# - Must not error when ~/.profile does not exist (e.g. inside `nix develop`).
# - Must still source ~/.profile when it exists.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASHRC="$REPO_ROOT/home/.bashrc"

TMP_WORK="$(mktemp -d)"
trap 'rm -rf "$TMP_WORK"' EXIT

FAKE_BIN="$TMP_WORK/bin"
FAKE_HOME="$TMP_WORK/home"
mkdir -p "$FAKE_BIN" "$FAKE_HOME"

# Stub uname (Darwin), ssh-agent/ssh-add/ps so the test is hermetic and offline.
cat >"$FAKE_BIN/uname" <<'EOF'
#!/usr/bin/env bash
echo "Darwin"
EOF
cat >"$FAKE_BIN/ps" <<'EOF'
#!/usr/bin/env bash
echo "99999 ssh-agent"
EOF
cat >"$FAKE_BIN/ssh-add" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$FAKE_BIN/uname" "$FAKE_BIN/ps" "$FAKE_BIN/ssh-add"

run_bashrc() {
	local rc_runner="$TMP_WORK/run_rc.sh"
	cat >"$rc_runner" <<'EOF'
PS1="$ "
# shellcheck source=/dev/null
source "$1"
printf 'PROFILE_MARKER=%s\n' "${TEST_PROFILE_LOADED:-no}"
EOF
	env -i \
		HOME="$FAKE_HOME" \
		USER="testuser" \
		TERM="xterm-256color" \
		SSH_AGENT_PID="99999" \
		PATH="$FAKE_BIN:/usr/bin:/bin" \
		bash --noprofile --norc "$rc_runner" "$BASHRC"
}

echo "[1/2] Testing Darwin startup with missing ~/.profile..."
rm -f "$FAKE_HOME/.profile"
err_missing="$TMP_WORK/stderr_missing.txt"
out_missing="$(run_bashrc 2>"$err_missing")"
if [ -s "$err_missing" ]; then
	echo "FAIL: unexpected stderr when ~/.profile is missing:" >&2
	cat "$err_missing" >&2
	exit 1
fi
if [ "$out_missing" != "PROFILE_MARKER=no" ]; then
	echo "FAIL: unexpected stdout when ~/.profile is missing: $out_missing" >&2
	exit 1
fi
echo "PASS: missing ~/.profile produced zero errors."

echo "[2/2] Testing Darwin startup with present ~/.profile..."
printf 'export TEST_PROFILE_LOADED=yes\n' >"$FAKE_HOME/.profile"
err_present="$TMP_WORK/stderr_present.txt"
out_present="$(run_bashrc 2>"$err_present")"
if [ -s "$err_present" ]; then
	echo "FAIL: unexpected stderr when ~/.profile exists:" >&2
	cat "$err_present" >&2
	exit 1
fi
if [ "$out_present" != "PROFILE_MARKER=yes" ]; then
	echo "FAIL: expected ~/.profile to be sourced, got: $out_present" >&2
	exit 1
fi
echo "PASS: present ~/.profile was sourced cleanly."
echo "[PASS] All macOS .bashrc regression checks passed."
