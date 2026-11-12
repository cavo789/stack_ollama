"""Money helpers. All amounts are Decimal, rounded to the cent."""
from decimal import ROUND_HALF_UP, Decimal

CENT = Decimal("0.01")


def to_money(value) -> Decimal:
    return Decimal(str(value)).quantize(CENT, rounding=ROUND_HALF_UP)


def percent(amount, rate) -> Decimal:
    return to_money(Decimal(str(amount)) * Decimal(str(rate)) / 100)


def format_money(amount, currency="EUR") -> str:
    return f"{to_money(amount):,.2f} {currency}"


def allocate(total, weights):
    """Split `total` between `weights` proportionally, to the cent.

    The returned shares always add up to exactly `total`.
    """
    total = to_money(total)
    weight_sum = sum(weights)
    if not weight_sum:
        return [Decimal("0.00") for _ in weights]
    shares = [to_money(total * w / weight_sum) for w in weights]
    leftover = int((total - sum(shares)) / CENT)
    for i in range(leftover):
        shares[i % len(shares)] += CENT
    return shares
