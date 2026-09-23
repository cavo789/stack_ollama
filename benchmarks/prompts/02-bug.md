This script always prints "Total errors: 0", even when the logs clearly contain errors. Why, and what is the minimal fix?

```bash
#!/usr/bin/env bash
set -euo pipefail

count_errors() {
    local log_file="$1"
    local errors=0

    grep -i 'error' "$log_file" | while read -r line; do
        if [[ "$line" != *"ignored"* ]]; then
            errors=$((errors + 1))
        fi
    done

    echo "$errors"
}

total=0
for f in /var/log/app/*.log; do
    n=$(count_errors "$f")
    total=$((total + n))
done
echo "Total errors: $total"
```
