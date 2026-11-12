"""Orders and invoices.

Invoice rule: every total printed on an invoice must equal the sum of the
corresponding column of its lines, to the cent.
"""
from dataclasses import dataclass
from decimal import Decimal

from shop.money import allocate, percent, to_money
from shop.pricing import coupon_rate


@dataclass
class OrderLine:
    sku: str
    qty: int
    unit_price: Decimal
    vat_rate: int


@dataclass
class PricedLine:
    sku: str
    gross: Decimal
    discount: Decimal
    net: Decimal
    vat: Decimal
    total: Decimal


@dataclass
class Totals:
    gross: Decimal
    discount: Decimal
    net: Decimal
    vat: Decimal
    total: Decimal


class Order:
    def __init__(self, order_id: str, coupon=None):
        self.order_id = order_id
        self.coupon = coupon
        self.lines = []

    def add_line(self, sku, qty, unit_price, vat_rate=21) -> None:
        if qty <= 0:
            print(f"ERROR: order {self.order_id}: invalid quantity for {sku}")
            raise ValueError("qty must be positive")
        self.lines.append(OrderLine(sku, qty, to_money(unit_price), vat_rate))
        print(f"order {self.order_id}: added {qty} x {sku}")

    def priced_lines(self):
        gross = [to_money(l.qty * l.unit_price) for l in self.lines]
        discount = percent(sum(gross), coupon_rate(self.coupon))
        shares = allocate(discount, gross)
        priced = []
        for line, g, d in zip(self.lines, gross, shares):
            net = g - d
            vat = percent(net, line.vat_rate)
            priced.append(PricedLine(line.sku, g, d, net, vat, net + vat))
        return priced

    def totals(self) -> Totals:
        lines = self.priced_lines()
        gross = sum((l.gross for l in lines), Decimal("0.00"))
        discount = percent(gross, coupon_rate(self.coupon))
        net = gross - discount
        net_by_rate = {}
        for line, priced in zip(self.lines, lines):
            net_by_rate[line.vat_rate] = net_by_rate.get(line.vat_rate, Decimal(0)) + priced.net
        vat = sum((percent(n, r) for r, n in net_by_rate.items()), Decimal("0.00"))
        return Totals(gross, discount, net, vat, net + vat)
