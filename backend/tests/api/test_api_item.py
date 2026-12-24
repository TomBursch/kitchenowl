import pytest


@pytest.mark.parametrize(
    "query,expected",
    [
        ("Bohnen", ["Bohnen", "Kidneybohnen", "TK Bohnen"]),
        ("sticks", ["Salamisticks"]),
        ("krauter", ["Kräuterbutter", "Frische Kräuter"]),
        ("Bohnn", ["Bohnen"]),
    ],
)
def test_search_item_by_name(user_client_with_household, household_id, query, expected):
    for item_name in [
        "TK Bohnen",
        "Kidneybohnen",
        "Bohnen",
        "Salamisticks",
        "Frische Kräuter",
        "Kräuterbutter",
    ]:
        response = user_client_with_household.post(
            f"/api/household/{household_id}/item", json={"name": item_name}
        )
        assert response.status_code == 200

    response = user_client_with_household.get(
        f"/api/household/{household_id}/item/search", query_string={"query": query}
    )
    assert response.status_code == 200
    assert [item["name"] for item in response.get_json()][: len(expected)] == expected
