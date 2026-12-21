import re

import pytest
from django.conf import settings
from django.template.loader import render_to_string

pytestmark = pytest.mark.area_pages


@pytest.mark.django_db
def test_patterns_gallery_requires_person_and_is_linked_from_home(client):
    assert client.get("/dev/patterns/").url == "/dev/people/"
    client.post("/dev/people/", {"email": "owner@example.invalid"})
    assert b'href="/dev/patterns/"' in client.get("/").content
    content = client.get("/dev/patterns/").content.decode()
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
    assert content.count('class="bars"') == 4
    examples = content.split("<h3>Examples</h3>", 1)[1].split("</article>", 1)[0]
    assert 'class="bars"' in examples
    assert "--card-colour" not in examples
    assert "--bar-colour" not in examples
    card_gallery = content.split(
        '<section class="patterns-section patterns-progress-examples">'
    )[0]
    assert card_gallery.count('class="card"') == 12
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


def test_progress_styles_use_accent_and_content_sized_columns():
    styles = (settings.BASE_DIR / "shared/static/shared/patterns.css").read_text()
    tokens = (settings.BASE_DIR / "shared/static/shared/tokens.css").read_text()
    assert "var(--bar-colour, var(--card-colour, var(--accent)))" in styles
    assert "grid-template-columns: max-content minmax(0, var(--bar-max))" in styles
    assert not re.search(r"\b\d+ch\b", styles)
    assert "@property --accent" in tokens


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
