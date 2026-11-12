#!/usr/bin/env bash
# Mutation check: the suite must pass on the real code and catch deliberate bugs.
. "$(dirname "$0")/../_lib.sh"
[ -f tests/test_pricing.py ] && [ -f tests/test_shipping.py ] || fail "test files missing"
cmp -s shop/pricing.py "$HERE/../../fixture/shop/pricing.py" && cmp -s shop/shipping.py "$HERE/../../fixture/shop/shipping.py" || fail "code under test was changed"
run() { python3 -m unittest tests.test_pricing tests.test_shipping >/dev/null 2>&1; }
run || fail "suite is red on the real code"
mutants=(
  'pricing.py|if qty >= 100:|if qty > 100:'
  'pricing.py|if qty >= 50:|if qty > 50:'
  'pricing.py|if qty >= 10:|if qty > 10:'
  'pricing.py|MAX_DISCOUNT = 20|MAX_DISCOUNT = 25'
  'pricing.py|.strip().upper()|.strip()'
  'pricing.py|return 12|return 21'
  'shipping.py|>= FREE_FROM|> FREE_FROM'
  'shipping.py|and not express and|and'
  'shipping.py|INCLUDED_KG = 2|INCLUDED_KG = 3'
  'shipping.py|Decimal("1.5")|Decimal("2")'
  'shipping.py|days // 2|days - 1'
  'shipping.py|"LU": 0|"LU": 1'
)
killed=0
for m in "${mutants[@]}"; do
  IFS='|' read -r file from to <<<"$m"
  cp "shop/$file" orig.py
  F="$from" T="$to" python3 -c 'import os,sys;s=open(sys.argv[1]).read();f=os.environ["F"];assert f in s,f;open(sys.argv[1],"w").write(s.replace(f,os.environ["T"],1))' "shop/$file" || fail "mutant does not apply: $from"
  run || killed=$((killed + 1))
  mv orig.py "shop/$file"
done
[ "$killed" -ge 10 ] || fail "only $killed/${#mutants[@]} mutants caught"
echo "PASS ($killed/${#mutants[@]} mutants caught)"
