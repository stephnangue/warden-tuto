import contextlib
import io
import tempfile
import unittest
from pathlib import Path

import notes


class NotesTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.file = Path(self.dir.name) / "notes.json"

    def tearDown(self):
        self.dir.cleanup()

    def run_cli(self, *args):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            notes.main(["--file", str(self.file), *args])
        return out.getvalue()

    def test_no_file_means_no_notes(self):
        self.assertEqual(notes.list_notes(self.file), [])

    def test_add_numbers_notes(self):
        self.assertEqual(notes.add(self.file, "buy milk")["id"], 1)
        self.assertEqual(notes.add(self.file, "call Sam")["id"], 2)

    def test_notes_are_saved(self):
        notes.add(self.file, "buy milk")
        self.assertEqual(notes.list_notes(self.file), [{"id": 1, "text": "buy milk"}])

    def test_cli(self):
        self.assertEqual(self.run_cli("add", "buy milk"), "1: buy milk\n")
        self.assertEqual(self.run_cli("list"), "1: buy milk\n")


if __name__ == "__main__":
    unittest.main()
