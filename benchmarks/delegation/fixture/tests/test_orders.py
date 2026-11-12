import unittest
from decimal import Decimal as D

from shop.orders import Order


class OrderTest(unittest.TestCase):
    def test_simple_order(self):
        order = Order("A1")
        order.add_line("AB-0001", 2, "10.00", 21)
        totals = order.totals()
        self.assertEqual(totals.gross, D("20.00"))
        self.assertEqual(totals.vat, D("4.20"))
        self.assertEqual(totals.total, D("24.20"))

    def test_coupon(self):
        order = Order("A2", coupon="welcome10")
        order.add_line("AB-0001", 1, "100.00", 21)
        self.assertEqual(order.totals().net, D("90.00"))
