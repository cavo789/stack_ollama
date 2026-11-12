import unittest
from shop.pagination import total_pages
class T(unittest.TestCase):
    def test_values(self):
        for items, per, want in [(20,10,2),(0,10,0),(1,10,1),(10,10,1),(11,10,2),(25,10,3),(7,1,7)]:
            self.assertEqual(total_pages(items, per), want)
    def test_invalid(self):
        with self.assertRaises(ValueError):
            total_pages(5, 0)
