import pytest


@pytest.mark.django_db
def test_owner_can_add_notes(client):
    client.post("/dev/people/", {"email": "owner@example.invalid"})
    client.post("/example/", {"text": "first note"})
    response = client.get("/example/")
    assert b"first note" in response.content
    assert b"Add note" in response.content


@pytest.mark.django_db
def test_view_only_cannot_add_notes(client):
    client.post("/dev/people/", {"email": "viewer@example.invalid"})
    client.post("/example/", {"text": "sneaky"})
    response = client.get("/example/")
    assert b"You can't add notes" in response.content
    assert b"sneaky" not in response.content
