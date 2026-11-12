"""Pagination helpers for list screens."""


def total_pages(total_items: int, per_page: int) -> int:
    """Number of pages needed to show `total_items`."""
    if per_page <= 0:
        raise ValueError("per_page must be positive")
    return total_items // per_page + 1


def page_slice(items, page: int, per_page: int):
    """Items of the 1-based `page`."""
    if page < 1:
        raise ValueError("page starts at 1")
    start = (page - 1) * per_page
    return items[start : start + per_page]
