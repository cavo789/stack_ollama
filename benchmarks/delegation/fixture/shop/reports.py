"""Back-office reports."""
from shop.money import format_money


def low_stock(catalog, threshold: int = 5):
    low = [p for p in catalog._products.values() if p.qty < threshold]
    if low:
        print(f"WARNING: {len(low)} products below {threshold} units")
    return low


def sales_summary(orders) -> str:
    if not orders:
        print("no orders to summarize")
        return "no sales"
    revenue = sum(order.totals().total for order in orders)
    print(f"summarized {len(orders)} orders")
    return f"{len(orders)} orders, {format_money(revenue)}"
