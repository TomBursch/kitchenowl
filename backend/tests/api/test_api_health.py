def test_health_reports_shoppinglist_ordering(client):
    response = client.get("/api/health/8M4F88S8ooi4sMbLBfkkV7ctWwgibW6V")

    assert response.status_code == 200
    assert response.get_json()["shoppinglist_ordering"] is True


def test_health_reports_shoppinglist_default(client):
    response = client.get("/api/health/8M4F88S8ooi4sMbLBfkkV7ctWwgibW6V")

    assert response.status_code == 200
    assert response.get_json()["shoppinglist_default"] is True
