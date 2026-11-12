"""Shipping costs and delays."""
from decimal import Decimal

from shop.money import to_money

ZONES = {"BE": 0, "NL": 0, "LU": 0, "FR": 1, "DE": 1}
BASE_COST = {0: Decimal("5.00"), 1: Decimal("8.00"), 2: Decimal("15.00")}
PER_KG = {0: Decimal("1.00"), 1: Decimal("1.50"), 2: Decimal("3.00")}
FREE_FROM = Decimal("100.00")
INCLUDED_KG = 2


def zone_of(country: str) -> int:
    return ZONES.get(country.upper(), 2)


def shipping_cost(weight_kg, country: str, subtotal, express: bool = False) -> Decimal:
    if weight_kg < 0:
        raise ValueError("weight cannot be negative")
    zone = zone_of(country)
    if zone == 0 and not express and Decimal(str(subtotal)) >= FREE_FROM:
        return Decimal("0.00")
    extra_kg = max(Decimal(str(weight_kg)) - INCLUDED_KG, Decimal(0))
    cost = BASE_COST[zone] + extra_kg * PER_KG[zone]
    if express:
        cost *= Decimal("1.5")
    return to_money(cost)


def estimated_days(country: str, express: bool = False) -> int:
    days = {0: 2, 1: 4, 2: 8}[zone_of(country)]
    if express:
        return max(1, days // 2)
    return days
