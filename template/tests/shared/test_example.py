import pytest

pytestmark = pytest.mark.area_example


@pytest.mark.django_db
def test_owner_can_add_notes(client):
    client.post("/dev/people/", {"email": "owner@example.invalid"})
    client.post("/example/", {"text": "first note"})
    response = client.get("/example/")
    assert b"first note" in response.content
    assert b"Add note" in response.content
    assert b"/static/shared/style.css" in response.content
    assert b'<label for="note-text">Note</label>' in response.content


@pytest.mark.django_db
def test_owner_cannot_add_note_longer_than_200_characters(client):
    client.post("/dev/people/", {"email": "owner@example.invalid"})
    response = client.post("/example/", {"text": "x" * 201})
    assert response.status_code == 400
    assert b"Ensure this value has at most 200 characters" in response.content
    assert b"x" * 201 not in response.content
    assert b'role="alert"' in response.content


@pytest.mark.django_db
def test_view_only_cannot_add_notes(client):
    client.post("/dev/people/", {"email": "viewer@example.invalid"})
    client.post("/example/", {"text": "sneaky"})
    response = client.get("/example/")
    assert b"You can't add notes" in response.content
    assert b"sneaky" not in response.content
