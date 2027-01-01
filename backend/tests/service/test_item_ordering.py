from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import patch

from app.jobs.cluster_shoppings import clusterShoppings
from app.jobs.item_ordering import ItemSort


def _drop(history_id: int, item_id: int, created_at: datetime):
    return SimpleNamespace(id=history_id, item_id=item_id, created_at=created_at)


def test_cluster_shoppings_preserves_descending_item_id_order():
    base = datetime(2027, 1, 1, 12, 0, 0, tzinfo=timezone.utc)
    item_order = [50, 40, 30, 20, 10]
    dropped = [
        _drop(idx + 1, item_id, base + timedelta(seconds=idx * 30))
        for idx, item_id in enumerate(item_order)
    ]

    with patch(
        "app.jobs.cluster_shoppings.History.find_dropped_by_shoppinglist_id",
        return_value=dropped,
    ):
        instances = clusterShoppings(1)

    assert instances == [item_order]


def test_cluster_shoppings_deduplicates_keeping_first_seen_order():
    base = datetime(2027, 1, 1, 12, 0, 0, tzinfo=timezone.utc)
    entries = [
        (50, 0),
        (40, 20),
        (50, 40),
        (30, 60),
        (20, 80),
        (40, 100),
        (10, 120),
    ]
    dropped = [
        _drop(idx + 1, item_id, base + timedelta(seconds=offset))
        for idx, (item_id, offset) in enumerate(entries)
    ]

    with patch(
        "app.jobs.cluster_shoppings.History.find_dropped_by_shoppinglist_id",
        return_value=dropped,
    ):
        instances = clusterShoppings(1)

    assert instances == [[50, 40, 30, 20, 10]]


def test_cluster_shoppings_sorts_out_of_order_timestamps():
    base = datetime(2027, 1, 1, 12, 0, 0, tzinfo=timezone.utc)
    dropped = [
        _drop(1, 10, base + timedelta(seconds=120)),
        _drop(2, 30, base + timedelta(seconds=60)),
        _drop(3, 50, base + timedelta(seconds=0)),
        _drop(4, 20, base + timedelta(seconds=90)),
        _drop(5, 40, base + timedelta(seconds=30)),
    ]

    with patch(
        "app.jobs.cluster_shoppings.History.find_dropped_by_shoppinglist_id",
        return_value=dropped,
    ):
        instances = clusterShoppings(1)

    assert instances == [[50, 40, 30, 20, 10]]


def test_item_sort_end_to_end_preserves_trip_order():
    base = datetime(2027, 1, 1, 12, 0, 0, tzinfo=timezone.utc)
    item_order = [50, 40, 30, 20, 10]
    dropped = [
        _drop(idx + 1, item_id, base + timedelta(seconds=idx * 30))
        for idx, item_id in enumerate(item_order)
    ]

    with patch(
        "app.jobs.cluster_shoppings.History.find_dropped_by_shoppinglist_id",
        return_value=dropped,
    ):
        instances = clusterShoppings(1)

    sorter = ItemSort()
    for items in instances:
        sorter.updateMatrix(items)

    assert sorter.topologicalSort() == item_order
