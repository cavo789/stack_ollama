import unittest

from shop.pagination import page_slice, total_pages


class PaginationTest(unittest.TestCase):
    def test_total_pages(self):
        self.assertEqual(total_pages(25, 10), 3)

    def test_slice(self):
        self.assertEqual(page_slice(list(range(25)), 3, 10), list(range(20, 25)))
