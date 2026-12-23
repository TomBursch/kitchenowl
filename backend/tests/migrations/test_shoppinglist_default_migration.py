from tests.migrations.test_shoppinglist_ordering_migration import (
    BEFORE,
    existing_data,
    flask_db,
    lists,
)


def test_shoppinglist_default_migration_on_existing_data(tmp_path):
    existing_data(tmp_path)
    before = lists(tmp_path)

    for _ in range(2):  # upgrade, downgrade, upgrade again
        flask_db(tmp_path, "upgrade", "e7c4a91f2d58")
        assert lists(tmp_path) == before
        flagged = lists(tmp_path, "id, is_default")
        assert [list_id for list_id, is_default in flagged if is_default] == [1, 2, 5]

        flask_db(tmp_path, "downgrade", BEFORE)
        assert lists(tmp_path) == before
