from django.core.exceptions import ValidationError
from django.shortcuts import redirect, render
from django.views.decorators.http import require_http_methods

from shared.access.models import Person
from shared.access.views import require_person

from .actions import add_note, list_notes


@require_person
@require_http_methods(["GET", "POST"])
def notes(request):
    can_add = request.person.level == Person.Level.OWNER
    if request.method == "POST":
        text = request.POST.get("text", "").strip()
        if text and can_add:
            try:
                add_note(request.person, text)
            except ValidationError as error:
                return render(
                    request,
                    "example/notes.html",
                    {
                        "notes": list_notes(request.person),
                        "can_add": can_add,
                        "error": error.messages[0],
                    },
                    status=400,
                )
        return redirect("example_notes")
    return render(
        request,
        "example/notes.html",
        {"notes": list_notes(request.person), "can_add": can_add},
    )
