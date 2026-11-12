import unittest
from decimal import Decimal as D
from shop.csv_import import ImportResult, parse_products as p
H = "sku,name,price,qty,category\n"
class T(unittest.TestCase):
    def test_ok(self):
        r = p(H + "AB-0001,Widget,9.50,3,Tools\n")
        self.assertIsInstance(r, ImportResult)
        self.assertEqual(r.errors, [])
        x = r.products[0]
        self.assertEqual((x.sku, x.name, x.price, x.qty, x.category), ("AB-0001", "Widget", D("9.50"), 3, "tools"))
        self.assertIsInstance(x.price, D); self.assertIsInstance(x.qty, int)
    def test_header(self):
        r = p("qty, price ,extra,name,sku\n3,1.00,z,W,AB-0001\n")
        self.assertEqual(r.products[0].category, "general"); self.assertEqual(r.products[0].qty, 3)
        with self.assertRaises(ValueError):
            p("sku,name,price\nAB-0001,W,1\n")
    def test_empty_category(self):
        self.assertEqual(p(H + "AB-0001,W,1,1,\n").products[0].category, "general")
    def test_line_numbers(self):
        self.assertEqual(p(H + "\nbad,W,1,1,\n\nAB-0001,,1,1,\n").errors, [(3, "invalid sku"), (5, "missing name")])
    def test_quotes_strip(self):
        x = p(H + '  AB-0001 , "Big, red" , 2 , 1 ,\n').products
        self.assertEqual(x[0].sku, "AB-0001")
        self.assertEqual(p(H + 'AB-0002,"Big, red",2,1,\n').products[0].name, "Big, red")
    def test_price(self):
        for bad in ["0", "0.00", "-1", "1.234", "abc", "NaN", "1e3", "Infinity", ""]:
            self.assertEqual(p(H + f"AB-0001,W,{bad},1,\n").errors, [(2, "invalid price")], bad)
        for good in ["1", "1.5", "1.50", "0.01"]:
            self.assertEqual(p(H + f"AB-0001,W,{good},1,\n").errors, [], good)
    def test_qty(self):
        for bad in ["-1", "1.0", "x", "", "+1"]:
            self.assertEqual(p(H + f"AB-0001,W,1,{bad},\n").errors, [(2, "invalid qty")], bad)
        self.assertEqual(p(H + "AB-0001,W,1,0,\n").products[0].qty, 0)
    def test_order_of_rules(self):
        self.assertEqual(p(H + "bad,,x,x,\n").errors, [(2, "invalid sku")])
        self.assertEqual(p(H + "AB-0001,,x,x,\n").errors, [(2, "missing name")])
        self.assertEqual(p(H + "AB-0001,W,x,x,\n").errors, [(2, "invalid price")])
    def test_sku_format(self):
        for bad in ["ab-0001", "AB-001", "AB-00011", "ABC-0001", "AB0001"]:
            self.assertEqual(p(H + f"{bad},W,1,1,\n").errors, [(2, "invalid sku")], bad)
    def test_duplicates(self):
        r = p(H + "AB-0001,First,1,1,\nAB-0001,Second,2,2,\n")
        self.assertEqual(r.errors, [(3, "duplicate sku")]); self.assertEqual([x.name for x in r.products], ["First"])
    def test_failed_row_does_not_reserve_sku(self):
        r = p(H + "AB-0001,W,x,1,\nAB-0001,W,1,1,\n")
        self.assertEqual(r.errors, [(2, "invalid price")]); self.assertEqual(len(r.products), 1)
