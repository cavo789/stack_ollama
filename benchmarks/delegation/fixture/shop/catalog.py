"""Product catalog."""
from dataclasses import dataclass
from decimal import Decimal


@dataclass
class Product:
    sku: str
    name: str
    price: Decimal
    qty: int
    category: str = "general"


class Catalog:
    def __init__(self):
        self._products = {}

    def add(self, product: Product) -> None:
        if product.sku in self._products:
            print(f"WARNING: replacing existing product {product.sku}")
        self._products[product.sku] = product
        print(f"added product {product.sku}")

    def get(self, sku: str) -> Product:
        try:
            return self._products[sku]
        except KeyError:
            print(f"ERROR: unknown product {sku}")
            raise

    def remove(self, sku: str) -> None:
        if self._products.pop(sku, None) is None:
            print(f"WARNING: cannot remove unknown product {sku}")
        else:
            print(f"removed product {sku}")

    def in_category(self, category: str):
        return [p for p in self._products.values() if p.category == category]
