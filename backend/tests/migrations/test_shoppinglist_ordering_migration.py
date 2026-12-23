import os
import sqlite3
import subprocess
import sys
from pathlib import Path

BACKEND = Path(__file__).resolve().parents[2]
BEFORE = "9be931bd22d6"
# (list id, household id): interleaved, so a per-household backfill cannot pass by accident
LISTS = [(1, 1), (2, 2), (3, 1), (4, 2), (5, 3)]


def flask_db(storage, *args):
    """Run Alembic on a throwaway SQLite database, independent of the app under test"""
    env = os.environ | {"STORAGE_PATH": str(storage), "DB_DRIVER": "sqlite"}
    env.pop("DB_NAME", None)
    subprocess.run(
        [sys.executable, "-m", "flask", "db", *args], cwd=BACKEND, env=env, check=True
    )


def query(storage, sql, parameters=()):
    with sqlite3.connect(storage / "database.db") as connection:
        return connection.execute(sql, parameters).fetchall()


def insert(storage, table, **values):
    """Insert a row, filling the other required columns of this revision with dummies"""
    for _, name, kind, not_null, default, primary in query(
        storage, f"PRAGMA table_info({table})"
    ):
        if not_null and default is None and not primary and name not in values:
            if "DATE" in kind:
                values[name] = "2026-01-01 00:00:00"
            else:
                values[name] = "x" if "CHAR" in kind or "TEXT" in kind else 0
    columns = ", ".join(values)
    marks = ", ".join("?" * len(values))
    query(
        storage,
        f"INSERT INTO {table} ({columns}) VALUES ({marks})",
        tuple(values.values()),
    )


def existing_data(storage):
    flask_db(storage, "upgrade", BEFORE)
    for household in (1, 2, 3):
        insert(storage, "household", id=household, name=f"Home {household}")
    for list_id, household in LISTS:
        insert(
            storage,
            "shoppinglist",
            id=list_id,
            household_id=household,
            name=f"List {list_id}",
        )


def lists(storage, columns="id, household_id, name"):
    return query(storage, f"SELECT {columns} FROM shoppinglist ORDER BY id")


def test_shoppinglist_ordering_migration_on_existing_data(tmp_path):
    existing_data(tmp_path)
    before = lists(tmp_path)

    flask_db(tmp_path, "upgrade", "b3f1a7d2c9e4")
    assert lists(tmp_path) == before
    assert lists(tmp_path, "ordering") == [(0,)] * len(LISTS)

    flask_db(tmp_path, "downgrade", BEFORE)
    assert lists(tmp_path) == before

    flask_db(tmp_path, "upgrade", "b3f1a7d2c9e4")
    assert lists(tmp_path) == before
