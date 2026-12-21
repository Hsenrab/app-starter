from datetime import date

from django import forms
from django.conf import settings
from django.contrib.messages import constants
from django.contrib.messages.storage.base import Message
from django.http import Http404
from django.shortcuts import render
from django.views.decorators.http import require_GET

from shared.access.views import require_person


@require_GET
def patterns(request):
    if not settings.DEVELOPMENT or settings.AZURE:
        raise Http404
    return require_person(show_patterns)(request)


def show_patterns(request):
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
            "progress_examples": examples,
            "segment_examples": [
                {
                    "label": "Artist",
                    "flags": [True, False, True],
                    "labels": [
                        {"title": "Drawing from life", "detail": "Done 03 Dec 26"},
                        {"title": "Printing", "detail": "Not done yet"},
                        {"title": "Painting", "detail": "Done 08 Dec 26"},
                    ],
                },
                {
                    "label": "Safety",
                    "flags": [True, True, False, False],
                    "labels": [
                        {"title": "Fire safety", "detail": "Done 03 Dec 26"},
                        {"title": "First aid", "detail": "Done 08 Dec 26"},
                        {"title": "Road safety", "detail": "Not done yet"},
                        {"title": "Water safety", "detail": "Not done yet"},
                    ],
                },
            ],
            "heading_fonts": [
                ("device", "Device font"),
                ("atkinson", "Atkinson Hyperlegible"),
                ("lato", "Lato"),
                ("nunito", "Nunito"),
                ("source", "Source Sans 3"),
            ],
            "example_form": form,
            "example_messages": [
                Message(constants.SUCCESS, "Your changes were saved."),
                Message(constants.WARNING, "Check the remaining details."),
                Message(constants.ERROR, "Something needs your attention."),
            ],
            "example_date": date(2026, 12, 8),
        },
    )
