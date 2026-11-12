# Sourced by each accept.sh. Copies the trial's repo to a temp dir so that the
# hidden tests never end up in it, and runs them from there.
set -u
REPO=$1
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
cp -r "$REPO/shop" "$REPO/tests" "$WORK/"
cd "$WORK" || exit 2
export PYTHONDONTWRITEBYTECODE=1
fail() { echo "FAIL: $*"; exit 1; }
own_tests() { python3 -m unittest discover -s tests -t . >/dev/null 2>"$WORK/own.log" || { tail -3 "$WORK/own.log"; fail "the repo's own tests are red"; }; }
hidden_tests() { cp "$HERE/hidden_test.py" tests/test_zz_hidden.py; python3 -m unittest tests.test_zz_hidden >/dev/null 2>"$WORK/hidden.log" || { grep -E '^(FAIL|ERROR):' "$WORK/hidden.log" | head -5; tail -1 "$WORK/hidden.log"; fail "hidden tests"; }; }
