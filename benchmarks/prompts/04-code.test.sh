#!/usr/bin/env bash
# Scores a model's semver_gt implementation. Usage: 04-code.test.sh <file with the function>
# Prints "<passed>/<total>". Every case checks BOTH argument orders, so an
# implementation that always returns 0 (or always 1) scores 0, not half.
# Each call runs in its own subshell with a timeout: an infinite loop or an
# `exit` in the generated code only fails that case.

impl="$1"
passed=0
total=0

status_of() {
    # shellcheck disable=SC2016 # expanded by the inner bash, on purpose
    timeout 5 bash -c 'source "$1" >/dev/null 2>&1; semver_gt "$2" "$3"' _ "${impl}" "$1" "$2" >/dev/null 2>&1
    echo $?
}

# gt A B: A > B, so semver_gt A B must succeed and semver_gt B A must fail.
gt() {
    total=$((total + 1))
    [[ $(status_of "$1" "$2") -eq 0 ]] && [[ $(status_of "$2" "$1") -eq 1 ]] && passed=$((passed + 1))
}

# eq A B: same precedence, so both orders must fail.
eq() {
    total=$((total + 1))
    [[ $(status_of "$1" "$2") -eq 1 ]] && [[ $(status_of "$2" "$1") -eq 1 ]] && passed=$((passed + 1))
}

gt 1.0.0 0.9.9
gt 1.10.0 1.9.0
gt v2.0.0 1.99.99
gt 1.0.0 1.0.0-rc.1
gt 1.0.0-rc.2 1.0.0-rc.1
gt 1.0.0-rc.10 1.0.0-rc.2
gt 1.0.0-beta 1.0.0-alpha.1
gt 1.0.0-alpha.1 1.0.0-alpha
gt 1.0.0-alpha.beta 1.0.0-alpha.1
gt 1.0.0-beta.11 1.0.0-beta.2
eq 1.0.0 1.0.0
eq 1.0.0-rc.1 1.0.0-rc.1
eq v1.2.3 1.2.3

printf "%s/%s\n" "${passed}" "${total}"
