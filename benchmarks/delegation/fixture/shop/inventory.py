"""Stock reservations on top of the catalog."""
from shop.catalog import Catalog


class Inventory:
    def __init__(self, catalog: Catalog):
        self.catalog = catalog
        self.reserved = {}

    def available(self, sku: str) -> int:
        return self.catalog.get(sku).qty - self.reserved.get(sku, 0)

    def reserve(self, sku: str, qty: int) -> bool:
        if qty <= 0:
            print(f"ERROR: invalid quantity {qty} for {sku}")
            return False
        if self.available(sku) < qty:
            print(f"WARNING: insufficient stock for {sku}: wanted {qty}")
            return False
        self.reserved[sku] = self.reserved.get(sku, 0) + qty
        print(f"reserved {qty} of {sku}")
        return True

    def release(self, sku: str, qty: int) -> None:
        held = self.reserved.get(sku, 0)
        if qty > held:
            print(f"WARNING: releasing {qty} of {sku} but only {held} held")
            qty = held
        self.reserved[sku] = held - qty
        print(f"released {qty} of {sku}")

    def commit(self, sku: str) -> None:
        held = self.reserved.pop(sku, 0)
        self.catalog.get(sku).qty -= held
        print(f"committed {held} of {sku}")
