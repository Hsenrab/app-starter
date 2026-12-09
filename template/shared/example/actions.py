from shared.actions import action

from .models import Note


@action(kind="read", level="view")
def list_notes(person):
    """List all notes."""
    return list(Note.objects.order_by("id"))


@action(kind="change", level="owner")
def add_note(person, text):
    """Add a note."""
    return Note.objects.create(text=text)
