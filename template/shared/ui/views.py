from django.conf import settings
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
    return render(request, "shared/patterns.html", {"progress_examples": examples})
