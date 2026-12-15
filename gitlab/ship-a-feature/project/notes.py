"""A small note keeper. Notes live in a JSON file."""

import argparse
import json
import sys
from pathlib import Path

DEFAULT_FILE = Path("notes.json")


def load(path):
    """Return the notes saved at path: none if the file doesn't exist yet."""
    if not path.exists():
        return []
    return json.loads(path.read_text())


def save(path, notes):
    path.write_text(json.dumps(notes, indent=2) + "\n")


def add(path, text):
    """Save a new note and return it."""
    notes = load(path)
    note = {"id": max((n["id"] for n in notes), default=0) + 1, "text": text}
    notes.append(note)
    save(path, notes)
    return note


def list_notes(path):
    return load(path)


def main(argv=None):
    parser = argparse.ArgumentParser(prog="notes", description=__doc__)
    parser.add_argument("--file", type=Path, default=DEFAULT_FILE, help="where notes are saved")
    commands = parser.add_subparsers(dest="command", required=True)
    add_command = commands.add_parser("add", help="add a note")
    add_command.add_argument("text")
    commands.add_parser("list", help="list the notes")
    args = parser.parse_args(argv)

    if args.command == "add":
        note = add(args.file, args.text)
        print(f"{note['id']}: {note['text']}")
    elif args.command == "list":
        for note in list_notes(args.file):
            print(f"{note['id']}: {note['text']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
