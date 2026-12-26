"""Tests for the rules that turn subjects and IDs into bindings. They need no language model."""
import contextlib
import io
import json
import pathlib
import socket
import tempfile
import unittest
import unittest.mock
import urllib.error

import assign


class AssignTests(unittest.TestCase):
    """Covers the subject list, the fixed number and the choice of a binding."""

    @classmethod
    def setUpClass(cls):
        """Loads the shipped subject list once."""
        cls.numbers, cls.broad = assign.load_subjects()

    def test_every_binding_has_subjects(self):
        """All 42 bindings can be reached, and every broad subject exists."""
        self.assertEqual({n for named in self.numbers.values() for n in named}, set(range(1, assign.BINDING_COUNT + 1)))
        self.assertLessEqual(self.broad, set(self.numbers))

    def test_fixed_number_matches_the_renderer(self):
        """The values are those the tests of the book renderer expect for the same IDs."""
        for podcast, binding in REFERENCE.items():
            self.assertEqual(assign.choose_binding(podcast, [], self.numbers, self.broad), binding)

    def test_clear_subject_decides_alone(self):
        """The ID picks among the bindings of a clear subject, further subjects do not matter."""
        subjects = ['Fotografie und Kameras', 'Bildung und Wissen']
        self.assertEqual({assign.choose_binding(str(i), subjects, self.numbers, self.broad) for i in range(50)}, {10, 21})

    def test_broad_subject_spreads(self):
        """The ID picks among all bindings named with a broad subject."""
        subjects = ['Nerds und Popkultur', 'Videospiele und Brettspiele']
        self.assertEqual({assign.choose_binding(str(i), subjects, self.numbers, self.broad) for i in range(50)},
                         {13, 14, 31})

    def test_long_texts_are_cut(self):
        """No podcast can ask a question that is larger than the model reads."""
        podcast = {'title': 'x' * 100_000, 'categories': [], 'description': 'y' * 100_000}
        question = assign.request_body(podcast, self.numbers, self.broad)['messages'][1]['content']
        self.assertLess(len(question), assign.TITLE_LIMIT + assign.DESCRIPTION_LIMIT + 100)

    def test_answer_ends_after_a_clear_subject(self):
        """Further subjects count only after a broad one, and naming them would take most of the time."""
        grammar = assign.answer_grammar({'Clear': [1], 'Broad': [2], 'Other': [3]}, {'Broad'})
        self.assertEqual(grammar.splitlines(), [
            r'root ::= " []" | " [\n    \"" (clear "\"" | broad ("\",\n    \"" any ("\",\n    \"" any)?)? "\"\n")',
            'clear ::= "Clear" | "Other"', 'broad ::= "Broad"', 'any ::= clear | broad'])

    def test_question_carries_the_beginning_of_the_answer(self):
        """The model writes only the subjects. The frame around them would take most of the time."""
        *_, last = assign.request_body({'title': '', 'categories': [], 'description': ''}, self.numbers, self.broad)['messages']
        self.assertEqual(last, {'role': 'assistant', 'content': assign.ANSWER_START})

    def test_model_names_lead_back_to_the_subjects(self):
        """The model reads clearer names, and the result holds the names of the list."""
        question = assign.request_body({'title': '', 'categories': [], 'description': ''}, self.numbers, self.broad)
        for subject, name in assign.MODEL_NAMES.items():
            with self.subTest(subject=subject):
                self.assertIn(subject, self.numbers)
                self.assertIn(f'- {name}\n', question['messages'][0]['content'])
                self.assertIn(f'"{name}"', question['grammar'])
                self.assertNotIn(f'"{subject}"', question['grammar'])
                self.assertEqual(assign.named_subjects(f' ["{name}"]'), [subject])

    def test_subjects_of_an_answer(self):
        """The server returns the answer with or without its given beginning."""
        for text, subjects in {' []': [], ' [\n    "A, b"': ['A, b'], ' [\n    "A",\n    "B",\n    "A"\n': ['A', 'B'],
                               assign.ANSWER_START + ' [\n    "A"': ['A']}.items():
            with self.subTest(text=text):
                self.assertEqual(assign.named_subjects(text), subjects)


class RunTests(unittest.TestCase):
    """A whole run with a stand-in for the model server."""

    def run_with(self, ask, port=0):
        """Runs three podcasts and returns the written results."""
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        podcasts, output = (pathlib.Path(folder.name) / name for name in ('podcasts.json', 'bindings.json'))
        podcasts.write_text(json.dumps([{'id': i, 'title': i, 'categories': [], 'description': ''} for i in 'abc']))
        arguments = ['assign.py', str(podcasts), str(output), '--model', 'none', '--port', str(port)]
        with unittest.mock.patch('sys.argv', arguments), unittest.mock.patch.object(assign, 'ask', ask), \
                unittest.mock.patch.object(assign, 'wait_until_ready'), \
                unittest.mock.patch.object(assign.subprocess, 'Popen'), contextlib.redirect_stdout(io.StringIO()):
            assign.main()
        return json.loads(output.read_text())

    def test_refused_podcast_stays_open(self):
        """A podcast the server refuses gets no binding, so the next run tries it again. The others go on."""
        def ask(_, podcast, *__):
            if podcast['id'] == 'b':
                raise urllib.error.HTTPError('', 400, 'too long', None, None)
            return ['Fotografie und Kameras']
        self.assertEqual(set(self.run_with(ask)), {'a', 'c'})

    def test_foreign_server_is_not_used(self):
        """A server that is left from another run may hold another model."""
        with socket.create_server(('127.0.0.1', 0)) as other, self.assertRaises(SystemExit):
            self.run_with(lambda *_: [], other.getsockname()[1])


#: ID and binding, the same as in the renderer.
REFERENCE = {'1': 25, '19': 2, '30': 7, '6': 29, '0': 8, '917393e3-1b1e-5cef-ace4-edaa54e1f810': 11}

if __name__ == '__main__':
    unittest.main()
