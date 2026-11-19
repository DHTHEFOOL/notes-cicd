def create(client, title="Mua sữa", content="2 hộp"):
    response = client.post("/notes", json={"title": title, "content": content})
    assert response.status_code == 201
    return response.json()


def test_create_note(client):
    note = create(client)
    assert note["id"] > 0
    assert note["title"] == "Mua sữa"
    assert note["content"] == "2 hộp"
    assert "created_at" in note and "updated_at" in note


def test_create_note_without_content_uses_empty_string(client):
    response = client.post("/notes", json={"title": "Chỉ có tiêu đề"})
    assert response.status_code == 201
    assert response.json()["content"] == ""


def test_create_note_with_empty_title_is_rejected(client):
    response = client.post("/notes", json={"title": "", "content": "x"})
    assert response.status_code == 422


def test_create_note_without_title_is_rejected(client):
    response = client.post("/notes", json={"content": "x"})
    assert response.status_code == 422


def test_list_notes_empty(client):
    response = client.get("/notes")
    assert response.status_code == 200
    assert response.json() == []


def test_list_notes_returns_all_in_order(client):
    a = create(client, title="A")
    b = create(client, title="B")
    response = client.get("/notes")
    assert response.status_code == 200
    assert [n["id"] for n in response.json()] == [a["id"], b["id"]]


def test_list_notes_pagination(client):
    for i in range(3):
        create(client, title=f"Note {i}")
    response = client.get("/notes", params={"skip": 1, "limit": 1})
    assert response.status_code == 200
    assert [n["title"] for n in response.json()] == ["Note 1"]


def test_get_note(client):
    note = create(client)
    response = client.get(f"/notes/{note['id']}")
    assert response.status_code == 200
    assert response.json() == note


def test_get_missing_note_returns_404(client):
    response = client.get("/notes/999999")
    assert response.status_code == 404


def test_update_note(client):
    note = create(client)
    response = client.put(
        f"/notes/{note['id']}", json={"title": "Mua bánh", "content": "1 ổ"}
    )
    assert response.status_code == 200
    body = response.json()
    assert body["id"] == note["id"]
    assert body["title"] == "Mua bánh"
    assert body["content"] == "1 ổ"


def test_update_missing_note_returns_404(client):
    response = client.put("/notes/999999", json={"title": "x"})
    assert response.status_code == 404


def test_delete_note(client):
    note = create(client)
    response = client.delete(f"/notes/{note['id']}")
    assert response.status_code == 204
    assert client.get(f"/notes/{note['id']}").status_code == 404


def test_delete_missing_note_returns_404(client):
    response = client.delete("/notes/999999")
    assert response.status_code == 404
