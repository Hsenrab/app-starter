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
    return render(request, "shared/patterns.html")
