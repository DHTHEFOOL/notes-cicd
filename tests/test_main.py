def test_root_returns_message(client):
    response = client.get("/")
    assert response.status_code == 200
    assert response.json() == {"message": "Notes API is running"}


def test_health_reports_database_connected(client):
    # Từ tuần 2, CI có PostgreSQL thật nên /health phải trả 200.
    response = client.get("/health")
    assert response.status_code == 200
    assert response.json() == {"status": "ok", "database": "connected"}
