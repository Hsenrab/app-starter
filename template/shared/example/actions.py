from shared.actions import action
from shared.records import stamp

from .models import Note


@action(kind="read", level="view")
def list_notes(person):
    """List all notes."""
    return list(Note.objects.select_related("changed_by").order_by("id"))


@action(kind="change", level="owner")
def add_note(person, text):
    """Add a note."""
    note = Note(text=text)
    stamp(note, person)
    note.full_clean()
    note.save()
    return note
