import random, unittest
from decimal import Decimal as D
from shop.money import allocate
from shop.orders import Order
class T(unittest.TestCase):
    def test_allocate_exact(self):
        rng = random.Random(7)
        for _ in range(3000):
            total = D(rng.randint(0, 3000)) / 100
            weights = [D(rng.randint(1, 50000)) / 100 for _ in range(rng.randint(1, 9))]
            shares = allocate(total, weights)
            self.assertEqual(sum(shares), total, (total, weights))
            self.assertTrue(all(s >= 0 for s in shares), (total, weights))
    def test_small_discount(self):
        self.assertEqual(sum(allocate("0.02", [D(1), D(1), D(1)])), D("0.02"))
    def test_invoices_add_up(self):
        rng = random.Random(11)
        for i in range(3000):
            o = Order(f"O{i}", coupon=rng.choice([None, "WELCOME10", "SPRING5", "VIP20"]))
            for n in range(rng.randint(1, 8)):
                o.add_line(f"S{n}", rng.randint(1, 5), D(rng.randint(1, 20000)) / 100, rng.choice([6, 12, 21]))
            lines, t = o.priced_lines(), o.totals()
            for col in ("gross", "discount", "net", "vat", "total"):
                self.assertEqual(sum(getattr(l, col) for l in lines), getattr(t, col), (col, i))
            self.assertEqual(t.net + t.vat, t.total)
            self.assertEqual(t.gross - t.discount, t.net)
