"""Tests for the rules that turn subjects and IDs into bindings. They need no language model."""
import unittest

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
        """The values come from `einband` in the JavaScript mockup."""
        for number, binding in REFERENCE.items():
            self.assertEqual(assign.choose_binding(f'playable-3135-{number}', [], self.numbers, self.broad), binding)

    def test_clear_subject_decides_alone(self):
        """The ID picks among the bindings of a clear subject, further subjects do not matter."""
        subjects = ['Fotografie und Kameras', 'Bildung und Wissen']
        self.assertEqual({assign.choose_binding(str(i), subjects, self.numbers, self.broad) for i in range(50)}, {10, 21})

    def test_broad_subject_spreads(self):
        """The ID picks among all bindings named with a broad subject."""
        subjects = ['Nerds und Popkultur', 'Videospiele und Brettspiele']
        self.assertEqual({assign.choose_binding(str(i), subjects, self.numbers, self.broad) for i in range(50)},
                         {13, 14, 31})


#: Cover number of the mockup and its binding: audiodump, Nerdic Talking, Kunst der Unvernunft, Chaosradio, Freak Show.
REFERENCE = {1: 25, 19: 2, 30: 7, 6: 29, 0: 8}

if __name__ == '__main__':
    unittest.main()
