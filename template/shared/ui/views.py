from datetime import date

from django import forms
from django.conf import settings
from django.contrib.messages import constants
from django.contrib.messages.storage.base import Message
from django.http import Http404
from django.shortcuts import render
from django.urls import reverse
from django.views.decorators.http import require_GET

from shared.access.views import require_person


@require_GET
def patterns(request):
    if not settings.DEVELOPMENT or settings.AZURE:
        raise Http404
    return require_person(show_patterns)(request)


def pick_list_context(request):
    filters = {name: request.GET.get(name, "") for name in ("q", "theme", "kind")}
    chosen = set(request.GET.getlist("chosen"))
    all_choices = [
        {
            "value": str(number),
            "label": f"Choice {number:02}",
            "theme": "Nature" if number % 2 else "Creative",
            "kind": "Indoor" if number % 3 else "Outdoor",
            "favourite": number % 2 == 0,
            "available": number % 3 != 0,
            "new": number > 15,
            "checked": str(number) in chosen,
        }
        for number in range(1, 31)
    ]
    chips = [
        {"name": name, "label": label, "checked": request.GET.get(name) == "1"}
        for name, label in (
            ("favourite", "Favourites"),
            ("available", "Available"),
            ("new", "New"),
        )
    ]
    choices = [
        choice
        for choice in all_choices
        if filters["q"].casefold() in choice["label"].casefold()
        and (not filters["theme"] or filters["theme"] == choice["theme"])
        and (not filters["kind"] or filters["kind"] == choice["kind"])
        and all(not chip["checked"] or choice[chip["name"]] for chip in chips)
    ]
    selects = []
    for name, label, options in (
        ("theme", "Theme", ("Nature", "Creative")),
        ("kind", "Place", ("Indoor", "Outdoor")),
    ):
        selects.append(
            {
                "name": name,
                "label": label,
                "options": [
                    {
                        "value": value,
                        "label": value or "All",
                        "selected": filters[name] == value,
                    }
                    for value in ("", *options)
                ],
            }
        )
    picker_id = (
        "folded-picker" if request.GET.get("picker") == "folded-picker" else "picker"
    )
    clear_params = request.GET.copy()
    for name in ("q", "theme", "kind", "favourite", "available", "new"):
        clear_params.pop(name, None)
    clear_query = clear_params.urlencode()
    url = reverse("patterns")
    return {
        "picker_id": picker_id,
        "filter_url": url,
        "clear_url": f"{url}?{clear_query}" if clear_query else url,
        "filters": filters,
        "selects": selects,
        "chips": chips,
        "choices": choices,
        "hidden_choices": [
            choice
            for choice in all_choices
            if choice["checked"] and choice not in choices
        ],
        "chosen_labels": [
            choice["label"] for choice in all_choices if choice["checked"]
        ],
        "total": len(all_choices),
        "choice_legend": "Choose activities",
        "active_filters": [
            value
            for value in (filters["q"], filters["theme"], filters["kind"])
            if value
        ]
        + [chip["label"] for chip in chips if chip["checked"]],
    }


def show_patterns(request):
    picker = pick_list_context(request)
    if request.headers.get("HX-Request") == "true" and not request.headers.get(
        "HX-History-Restore-Request"
    ):
        picker["update_chosen"] = picker["picker_id"] == "folded-picker"
        if request.headers.get("HX-Trigger-Name") == "chosen":
            picker["selection_update"] = True
            return render(request, "shared/patterns/pick_selection.html", picker)
        return render(request, "shared/patterns/pick_results.html", picker)

    examples = [
        {"label": "Not started", "done": 0, "needed": 7},
        {"label": "Complete", "done": 7, "needed": 7},
        {"label": "Over target", "done": 5, "needed": 4},
        {"label": "Many parts", "done": 15, "needed": 20},
        {"label": "Minutes", "done": 445, "needed": 240, "unit": "min"},
        {"label": "Parts 1 and 3", "flags": [True, False, True]},
    ]

    class ExampleForm(forms.Form):
        name = forms.CharField(label="Name")
        email = forms.EmailField(label="Email")

    form = ExampleForm({"name": "", "email": "not-an-email"})
    form.is_valid()
    return render(
        request,
        "shared/patterns.html",
        {
            **picker,
            "progress_examples": examples,
            "example_form": form,
            "example_messages": [
                Message(constants.SUCCESS, "Your changes were saved."),
                Message(constants.WARNING, "Check the remaining details."),
                Message(constants.ERROR, "Something needs your attention."),
            ],
            "example_date": date(2026, 12, 8),
            "tick_choices": [
                {
                    "value": number,
                    "label": f"Activity {number}",
                    "note": "Already completed" if number in (3, 7) else "",
                }
                for number in range(1, 11)
            ],
        },
    )
