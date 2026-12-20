import pytest

pytestmark = pytest.mark.area_pages


@pytest.mark.django_db
def test_patterns_gallery_requires_person_and_is_linked_from_home(client):
    assert client.get("/dev/patterns/").url == "/dev/people/"
    client.post("/dev/people/", {"email": "owner@example.invalid"})
    assert b'href="/dev/patterns/"' in client.get("/").content
    content = client.get("/dev/patterns/").content.decode()
    assert content.count('class="cards"') == 2
    assert content.count('class="cards-container"') == 2
    assert content.count('class="card"') == 8
    assert content.count("--card-colour:") == 6
    assert content.count('<summary class="card__heading">') == 1


@pytest.mark.parametrize(("development", "azure"), [(False, False), (True, True)])
def test_patterns_gallery_is_development_only(client, settings, development, azure):
    settings.DEVELOPMENT = development
    settings.AZURE = azure
    assert client.get("/dev/patterns/").status_code == 404
