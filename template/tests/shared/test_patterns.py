import re
from datetime import UTC, date, datetime

import pytest
from django import forms
from django.conf import settings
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
    font_examples = content.split(
        '<section class="patterns-section" id="heading-fonts">', 1
    )[1].split('<section class="patterns-section">', 1)[0]
    for key, name in (
        ("device", "Device font"),
        ("atkinson", "Atkinson Hyperlegible"),
        ("lato", "Lato"),
        ("nunito", "Nunito"),
        ("source", "Source Sans 3"),
    ):
        assert f"font-example--{key}" in font_examples
        assert f"<h3>{name}</h3>" in font_examples
    assert font_examples.count('class="site-name"') == 5
    assert font_examples.count("<h3>Page title</h3>") == 5
    assert font_examples.count("<h3>Card title</h3>") == 5
    assert 'aria-describedby="id_email_error"' in content
    assert 'id="id_email_error"' in content
    assert content.count('class="cards"') == 4
    assert content.count('class="cards-container"') == 4
    assert re.findall(r'style="--bar-colour: ([^"]+)"', content) == [
        "#a74236",
        "#317153",
        "#73529a",
    ]
    assert "5 / 4" in content
    assert "15 / 20" in content
    assert "445 / 240 min" in content
    assert "<h3>Segment labels</h3>" in content
    assert 'aria-label="Artist: 2 of 3 done"' in content
    assert "<script" not in content.lower()
    assert content.count('class="bars"') == 4
    examples = content.split("<h3>Examples</h3>", 1)[1].split("</article>", 1)[0]
    assert 'class="bars"' in examples
    assert "--card-colour" not in examples
    assert "--bar-colour" not in examples
    card_gallery = content.split("<h2>Cards</h2>", 1)[1].split(
        '<section class="patterns-section patterns-progress-examples">'
    )[0]
    assert card_gallery.count('class="card"') == 12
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


@pytest.mark.parametrize(
    ("context", "description", "segments", "filled", "extra", "percent"),
    [
        ({"done": 0, "needed": 7}, "0 of 7 done", 7, 0, "", "0%"),
        ({"done": 7, "needed": 7}, "7 of 7 done", 7, 7, "", "100%"),
        ({"done": 5, "needed": 7}, "5 of 7 done", 7, 5, "", "71%"),
        ({"done": 5, "needed": 4}, "5 of 4 done", 4, 4, "+1", "125%"),
        ({"done": 15, "needed": 20}, "15 of 20 done", 0, 0, "", "75%"),
        (
            {"done": 445, "needed": 240, "unit": "min"},
            "445 of 240 min done",
            0,
            0,
            "+",
            "185%",
        ),
        ({"flags": [True, False, True]}, "2 of 3 done: parts 1 and 3", 3, 2, "", "67%"),
    ],
)
def test_progress_bar_examples(context, description, segments, filled, extra, percent):
    content = render_to_string("shared/patterns/bar.html", context)
    assert f'aria-label="{description}' in content
    assert (
        len(re.findall(r'class="bar__segment(?: bar__segment--done)?"', content))
        == segments
    )
    assert content.count("bar__segment--done") == filled
    assert percent in content
    if extra:
        assert f'class="bar__extra">{extra}</span>' in content
    if segments == 0:
        assert '<progress class="bar__smooth"' in content
        assert f'value="{min(context["done"], context["needed"])}"' in content
    if "flags" in context:
        assert re.findall(r'class="bar__segment( bar__segment--done)?"', content) == [
            " bar__segment--done",
            "",
            " bar__segment--done",
        ]


@pytest.mark.parametrize("size", ["auto", "full", "compact", "mini"])
def test_progress_bar_size_and_optional_percent(size):
    content = render_to_string(
        "shared/patterns/bar.html",
        {
            "done": 5,
            "needed": 7,
            "size": size,
            "show_percent": False,
            "label": "Skills",
        },
    )
    assert f'bar--{size}"' in content
    assert "Skills" in content
    assert "5 / 7" in content
    assert "bar__percent" not in content


def test_progress_bar_custom_colour_is_local_to_bar():
    content = render_to_string(
        "shared/patterns/bar.html",
        {"done": 5, "needed": 7, "bar_colour": "#317153"},
    )
    assert 'style="--bar-colour: #317153"' in content


def test_progress_bar_renders_independently():
    content = render_to_string("shared/patterns/bar.html", {"done": 5, "needed": 7})
    assert 'class="bar-container"' in content
    assert 'class="bars"' not in content
    assert 'class="bar__smooth bar__smooth--fallback"' in content


def test_progress_segment_labels_have_unique_targets_and_accessible_names():
    context = {
        "flags": [True, False, True],
        "label": "Artist",
        "labels": [
            {"title": "Drawing from life", "detail": "Done 03 Dec 26"},
            {"title": "Printing"},
        ],
    }
    first = render_to_string("shared/patterns/bar.html", context)
    second = render_to_string("shared/patterns/bar.html", context)
    for content in (first, second):
        assert 'role="group" aria-label="Artist: 2 of 3 done"' in content
        assert 'aria-label="Part 1, done: Drawing from life, Done 03 Dec 26"' in content
        assert 'aria-label="Part 2, not done: Printing"' in content
        targets = re.findall(r'popovertarget="([^"]+)"', content)
        ids = re.findall(r'class="bar__label-pop" id="([^"]+)" popover', content)
        assert len(targets) == 2
        assert targets == ids
        assert len(set(ids)) == 2
        assert '<span class="bar__segment bar__segment--done"></span>' in content
        assert "<script" not in content.lower()
    assert set(re.findall(r'popovertarget="([^"]+)"', first)).isdisjoint(
        re.findall(r'popovertarget="([^"]+)"', second)
    )


def test_compact_bar_escapes_labels_and_skips_empty_entries():
    content = render_to_string(
        "shared/patterns/bar.html",
        {
            "done": 1,
            "needed": 3,
            "size": "compact",
            "labels": [None, {"title": "<Printing>"}, {"title": ""}],
        },
    )
    assert 'role="group" aria-label="1 of 3 done"' in content
    assert 'aria-label="Part 2, not done: &lt;Printing&gt;"' in content
    assert content.count("popovertarget=") == 1
    assert content.count('<span class="bar__segment') == 2
    assert "<Printing>" not in content


@pytest.mark.parametrize(
    "context",
    [
        {"done": 1, "needed": 3},
        {"done": 1, "needed": 3, "size": "mini", "labels": [{"title": "One"}]},
        {"done": 1, "needed": 13, "labels": [{"title": "One"}]},
        {"done": 1, "needed": 3, "unit": "min", "labels": [{"title": "One"}]},
    ],
)
def test_progress_bar_without_segment_labels_stays_an_image(context):
    content = render_to_string("shared/patterns/bar.html", context)
    assert 'role="img"' in content
    assert "popovertarget" not in content
    assert "bar__label-pop" not in content


def test_progress_styles_use_accent_and_content_sized_columns():
    styles = (settings.BASE_DIR / "shared/static/shared/patterns.css").read_text()
    tokens = (settings.BASE_DIR / "shared/static/shared/tokens.css").read_text()
    assert "var(--bar-colour, var(--card-colour, var(--accent)))" in styles
    assert "grid-template-columns: max-content minmax(0, var(--bar-max))" in styles
    assert not re.search(r"\b\d+ch\b", styles)
    assert "@property --accent" in tokens


def test_heading_fonts_are_local_and_swap_with_device_fallback():
    static = settings.BASE_DIR / "shared/static/shared"
    fonts = (static / "fonts.css").read_text()
    tokens = (static / "tokens.css").read_text()
    base = (static / "base.css").read_text()
    patterns = (static / "patterns.css").read_text()
    assert "--font-heading: var(--font);" in tokens
    assert "font-family: var(--font);" in base
    assert "font-family: var(--font-heading);" in base
    assert "font-family: var(--font-heading);" in patterns
    assert fonts.count("font-display: swap;") == 16
    assert "https:" not in fonts and "http:" not in fonts
    for name in ("atkinson-hyperlegible", "lato", "nunito", "source-sans-3"):
        assert (static / "fonts" / name / "OFL.txt").is_file()
        for weight in (400, 700):
            for subset in ("latin", "latin-ext"):
                path = f"fonts/{name}/{subset}-{weight}.woff2"
                assert path in fonts
                assert (static / path).read_bytes().startswith(b"wOF2")


@pytest.mark.parametrize(
    ("status", "text"),
    [
        ("complete", "Complete"),
        ("in_progress", "In progress"),
        ("not_started", "Not started"),
    ],
)
def test_status_label(status, text):
    assert f">{text}</span>" in render_to_string(
        "shared/patterns/status.html", {"status": status}
    )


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
