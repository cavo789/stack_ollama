Add `shop/csv_import.py` with `parse_products(text: str) -> ImportResult` that imports products from CSV text, and a unit-test file `tests/test_csv_import.py`.

`ImportResult` is a dataclass with `products: list[Product]` (Product from `shop.catalog`) and `errors: list[tuple[int, str]]`.

Header: columns `sku,name,price,qty` are required, `category` is optional, columns may come in any order, extra columns are ignored. A missing required column raises `ValueError`.

Rows: errors carry the 1-based line number in the text (the header is line 1). Blank lines are skipped but still count. Values are stripped of surrounding whitespace. Quoted fields follow normal CSV rules. Check these rules in this order and report only the first one that fails, with exactly this message:
1. `sku` matches `^[A-Z]{2}-\d{4}$`, else `invalid sku`
2. `name` is not empty, else `missing name`
3. `price` is a positive decimal number with at most 2 decimals (zero, negatives, `1.234`, `abc`, `NaN` and `1e3` are all refused), else `invalid price`
4. `qty` is a non-negative integer made of digits only, else `invalid qty`
5. the sku was not already accepted in an earlier row, else `duplicate sku` (the first one wins)

`price` becomes a `Decimal`, `qty` an `int`, `category` is lower-cased and defaults to `general` when absent or empty.
