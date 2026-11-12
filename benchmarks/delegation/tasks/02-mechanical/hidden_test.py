import pathlib, unittest
from decimal import Decimal as D
from shop.catalog import Catalog, Product
from shop.customers import Customer, CustomerRegistry
from shop.inventory import Inventory
from shop.notifications import send_email, send_sms
from shop.orders import Order
from shop.reports import low_stock, sales_summary
class T(unittest.TestCase):
    def logs(self, name, level, msg, fn):
        with self.assertLogs(name, level=level) as cm:
            fn()
        self.assertIn(msg, [r.getMessage() for r in cm.records if r.levelname == level])
    def test_no_print_left(self):
        for f in pathlib.Path("shop").glob("*.py"):
            self.assertNotIn("print(", f.read_text(), f)
    def test_catalog(self):
        c = Catalog(); p = Product("AB-0001", "x", D("1"), 1)
        self.logs("shop.catalog", "INFO", "added product AB-0001", lambda: c.add(p))
        self.logs("shop.catalog", "WARNING", "replacing existing product AB-0001", lambda: c.add(p))
        self.logs("shop.catalog", "WARNING", "cannot remove unknown product ZZ", lambda: c.remove("ZZ"))
        def get():
            with self.assertRaises(KeyError):
                c.get("ZZ")
        self.logs("shop.catalog", "ERROR", "unknown product ZZ", get)
    def test_inventory(self):
        c = Catalog(); c.add(Product("AB-0001", "x", D("1"), 3)); i = Inventory(c)
        self.logs("shop.inventory", "ERROR", "invalid quantity 0 for AB-0001", lambda: i.reserve("AB-0001", 0))
        self.logs("shop.inventory", "WARNING", "insufficient stock for AB-0001: wanted 9", lambda: i.reserve("AB-0001", 9))
        self.logs("shop.inventory", "INFO", "reserved 1 of AB-0001", lambda: i.reserve("AB-0001", 1))
        self.logs("shop.inventory", "WARNING", "releasing 5 of AB-0001 but only 1 held", lambda: i.release("AB-0001", 5))
        self.assertEqual(i.reserved["AB-0001"], 0)
    def test_customers(self):
        r = CustomerRegistry()
        self.logs("shop.customers", "ERROR", "invalid email nope", lambda: r.register(Customer("nope", "n")))
        self.logs("shop.customers", "INFO", "registered customer a@b.c", lambda: r.register(Customer("A@b.c", "n")))
        self.logs("shop.customers", "WARNING", "customer a@b.c already registered", lambda: r.register(Customer("a@b.c", "n")))
        self.logs("shop.customers", "INFO", "customer a@b.c moved from standard to gold", lambda: r.upgrade("a@b.c", "gold"))
    def test_notifications(self):
        self.logs("shop.notifications", "ERROR", "cannot send email to x", lambda: send_email("x", "s"))
        self.logs("shop.notifications", "WARNING", "empty subject for email to a@b", lambda: send_email("a@b", ""))
        self.logs("shop.notifications", "ERROR", "invalid phone number 12", lambda: send_sms("12", "t"))
        self.logs("shop.notifications", "WARNING", "sms to +3 truncated", lambda: send_sms("+3", "x" * 161))
        self.logs("shop.notifications", "INFO", "sms sent to +3", lambda: send_sms("+3", "t"))
    def test_orders_reports(self):
        o = Order("A1")
        self.logs("shop.orders", "INFO", "order A1: added 1 x S", lambda: o.add_line("S", 1, "1"))
        def bad():
            with self.assertRaises(ValueError):
                o.add_line("S", 0, "1")
        self.logs("shop.orders", "ERROR", "order A1: invalid quantity for S", bad)
        self.logs("shop.reports", "INFO", "no orders to summarize", lambda: sales_summary([]))
        c = Catalog(); c.add(Product("AB-0001", "x", D("1"), 1))
        self.logs("shop.reports", "WARNING", "1 products below 5 units", lambda: low_stock(c))
