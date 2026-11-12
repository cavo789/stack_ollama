#!/usr/bin/env bash
. "$(dirname "$0")/../_lib.sh"
[ -f shop/csv_import.py ] || fail "shop/csv_import.py missing"
[ -f tests/test_csv_import.py ] || fail "tests/test_csv_import.py missing"
own_tests; hidden_tests; echo PASS
