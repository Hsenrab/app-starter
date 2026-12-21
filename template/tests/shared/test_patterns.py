import re
from datetime import UTC, date, datetime

import pytest
from django import forms
from django.contrib import messages
from django.template import Context, Template
from django.template.loader import render_to_string
from django.utils import timezone as django_timezone

pytestmark = pytest.mark.area_pages


@pytest.mark.django_db
def test_patterns_gallery_requires_person_and_is_linked_from_home(client):
    assert client.get("/dev/patterns/").url == "/dev/people/"
    client.post("/dev/people/", {"email": "owner@example.invalid"})
    assert b'href="/dev/patterns/"' in client.get("/").content
    content = client.get("/dev/patterns/").content.decode()
    assert 'aria-describedby="id_email_error"' in content
    assert 'id="id_email_error"' in content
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


@pytest.mark.django_db
def test_messages_share_one_box_before_title(client):
    client.post("/dev/people/", {"email": "owner@example.invalid"})
    request = client.get("/example/").wsgi_request
    messages.success(request, "Saved one")
    messages.warning(request, "Check two")
    messages.error(request, "Fix three")
    content = render_to_string("example/import.html", request=request)
    assert content.count('class="message-box ') == 1
    assert content.index("Saved one") < content.index("<h1>")
    assert "Check two" in content and "Fix three" in content
    assert 'message-box--error" role="alert"' in content


@pytest.mark.django_db
def test_success_message_is_polite_and_only_shown_once(client):
    client.post("/dev/people/", {"email": "owner@example.invalid"})
    client.post("/example/", {"text": "Test"})
    content = client.get("/example/").content.decode()
    assert content.count("Note saved.") == 1
    assert 'message-box--success" role="status"' in content
    assert content.index("Note saved.") < content.index("<h1>")
    assert "Note saved." not in client.get("/example/").content.decode()


def test_error_summary_links_to_each_field():
    class ExampleForm(forms.Form):
        first = forms.CharField()
        second = forms.CharField()

    form = ExampleForm({})
    content = render_to_string("shared/patterns/error_summary.html", {"form": form})
    assert "There is a problem" in content
    assert 'href="#id_first"' in content
    assert 'href="#id_second"' in content


def test_dates_and_confirmation_values():
    template = Template(
        "{% load shared_ui %}{{ first|display_date }}|{{ second|display_date }}"
    )
    assert (
        template.render(
            Context({"first": date(2026, 12, 8), "second": date(2025, 5, 12)})
        )
        == "08 Dec 26|12 May 25"
    )
    content = render_to_string(
        "shared/patterns/value.html", {"value": date(2026, 9, 8)}
    )
    assert '<time datetime="2026-09-08">08 Sep 26</time>' in content


def test_datetime_uses_local_date_for_confirmation():
    value = datetime(2026, 12, 8, 0, 30, tzinfo=UTC)
    with django_timezone.override("America/New_York"):
        content = render_to_string("shared/patterns/value.html", {"value": value})
        assert '<time datetime="2026-12-07">07 Dec 26</time>' in content
        template = Template(
            "{% load shared_ui tz %}{% localtime off %}"
            "{{ value|display_date }}{% endlocaltime %}"
        )
        assert template.render(Context({"value": value})) == "08 Dec 26"
