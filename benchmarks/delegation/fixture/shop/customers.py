"""Customer registry."""
from dataclasses import dataclass


@dataclass
class Customer:
    email: str
    name: str
    tier: str = "standard"
    country: str = "BE"


class CustomerRegistry:
    def __init__(self):
        self._by_email = {}

    def register(self, customer: Customer) -> bool:
        if "@" not in customer.email:
            print(f"ERROR: invalid email {customer.email}")
            return False
        key = customer.email.lower()
        if key in self._by_email:
            print(f"WARNING: customer {key} already registered")
            return False
        self._by_email[key] = customer
        print(f"registered customer {key}")
        return True

    def upgrade(self, email: str, tier: str) -> None:
        customer = self._by_email[email.lower()]
        print(f"customer {email} moved from {customer.tier} to {tier}")
        customer.tier = tier

    def find(self, email: str):
        return self._by_email.get(email.lower())
