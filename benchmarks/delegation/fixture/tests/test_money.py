import unittest
from decimal import Decimal as D

from shop.money import allocate, format_money, percent, to_money


class MoneyTest(unittest.TestCase):
    def test_rounding(self):
        self.assertEqual(to_money("1.005"), D("1.01"))

    def test_percent(self):
        self.assertEqual(percent("19.99", 21), D("4.20"))

    def test_format(self):
        self.assertEqual(format_money("1234.5"), "1,234.50 EUR")

    def test_allocate_thirds(self):
        self.assertEqual(sum(allocate("10", [1, 1, 1])), D("10.00"))
