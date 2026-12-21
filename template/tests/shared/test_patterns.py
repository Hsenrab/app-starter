import re

import pytest

pytestmark = pytest.mark.area_pages


@pytest.mark.django_db
def test_patterns_gallery_requires_person_and_is_linked_from_home(client):
    assert client.get("/dev/patterns/").url == "/dev/people/"
    client.post("/dev/people/", {"email": "owner@example.invalid"})
    assert b'href="/dev/patterns/"' in client.get("/").content
    content = client.get("/dev/patterns/").content.decode()
    assert content.count('class="cards"') == 4
    assert content.count('class="cards-container"') == 4
    assert content.count('class="card"') == 12
    assert content.count('type="checkbox"') == 10
    assert content.count('type="radio"') == 2
    assert "<legend>Choose a time</legend>" in content
    assert content.count('class="choice-group"') == 3
    for legend, variant, name in (
        ("Activities in a row", "choice-options", "activity-row"),
        (
            "Activities in a list",
            "choice-options choice-options--list",
            "activity-list",
        ),
    ):
        group = content.split(f"<legend>{legend}</legend>", 1)[1].split(
            "</fieldset>", 1
        )[0]
        assert f'<div class="{variant}">' in group
        options = group.split("</div>", 1)[0]
        assert re.findall(rf'name="{name}" value="(\w+)"', options) == [
            "walk",
            "read",
            "sing",
            "cook",
            "draw",
        ]
    assert content.count("--card-colour:") == 8
    assert content.count('<summary class="card__heading">') == 2
    narrow = content.split(
        '<section class="patterns-section patterns-narrow-example">'
    )[1]
    boxes = re.findall(
        r'<div class="cards-container"><div class="cards">(.*?)</div></div>',
        narrow,
        re.DOTALL,
    )
    assert [box.count('class="card"') for box in boxes] == [2, 2, 2]
    for heading in (
        "Terracotta",
        "Green",
        "Plum",
        "Ochre",
        "App accent",
        "Folded card",
    ):
        assert heading in narrow


@pytest.mark.parametrize(("development", "azure"), [(False, False), (True, True)])
def test_patterns_gallery_is_development_only(client, settings, development, azure):
    settings.DEVELOPMENT = development
    settings.AZURE = azure
    assert client.get("/dev/patterns/").status_code == 404
