"""Price rules: customer tiers, volume discounts, coupons and VAT."""
from decimal import Decimal

from shop.money import percent, to_money

TIER_DISCOUNT = {"standard": 0, "silver": 5, "gold": 10}
COUPONS = {"WELCOME10": 10, "SPRING5": 5, "VIP20": 20}
MAX_DISCOUNT = 20


def volume_discount(qty: int) -> int:
    if qty >= 100:
        return 15
    if qty >= 50:
        return 10
    if qty >= 10:
        return 5
    return 0


def unit_price(base, qty: int, tier: str = "standard") -> Decimal:
    """Price of one unit. Tier and volume discounts add up, capped at MAX_DISCOUNT."""
    if qty <= 0:
        raise ValueError("qty must be positive")
    if Decimal(str(base)) < 0:
        raise ValueError("base price cannot be negative")
    if tier not in TIER_DISCOUNT:
        raise ValueError(f"unknown tier {tier}")
    rate = min(TIER_DISCOUNT[tier] + volume_discount(qty), MAX_DISCOUNT)
    return to_money(Decimal(str(base)) - percent(base, rate))


def coupon_rate(code) -> int:
    """Percentage for a coupon code, case-insensitive. Unknown or empty: 0."""
    if not code:
        return 0
    return COUPONS.get(code.strip().upper(), 0)


def vat_rate(category: str) -> int:
    if category in ("food", "books"):
        return 6
    if category == "catering":
        return 12
    return 21
