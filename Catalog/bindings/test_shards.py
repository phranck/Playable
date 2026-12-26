"""Tests for the division of the mass run into jobs and for the union of their results."""
import json
import pathlib
import tempfile
import unittest

import shards


class SplitTests(unittest.TestCase):
    """Which job computes which podcasts."""

    LISTS = {'en': [{'id': f'en{n}'} for n in range(6)], 'fr': [{'id': f'fr{n}'} for n in range(3)]}

    def ids(self, **options):
        """Returns the IDs of every job."""
        return [[podcast['id'] for podcast in part] for part in shards.split(self.LISTS, **options)]

    def test_every_podcast_once(self):
        """The jobs together hold every podcast exactly once and differ by at most one podcast."""
        parts = self.ids(known=set(), size=2, most=256)
        self.assertEqual(sorted(i for part in parts for i in part), sorted(p['id'] for l in self.LISTS.values() for p in l))
        self.assertEqual(sorted(map(len, parts)), [1, 2, 2, 2, 2])

    def test_known_podcasts_are_left_out(self):
        """A later run goes on where the earlier one stopped."""
        self.assertEqual(self.ids(known={f'en{n}' for n in range(6)}, size=9, most=256), [['fr0', 'fr1', 'fr2']])

    def test_every_language_starts_with_its_most_popular(self):
        """When a run has no room for all, each language gets the same share."""
        self.assertEqual(self.ids(known=set(), size=3, most=1), [['en0', 'fr0', 'en1']])

    def test_nothing_left(self):
        """Without open podcasts there is no job."""
        self.assertEqual(shards.split({'en': [{'id': 'a'}]}, known={'a'}, size=3, most=256), [])


class MergeTests(unittest.TestCase):
    """The union of the results."""

    def setUp(self):
        """Makes an empty directory."""
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = pathlib.Path(folder.name)

    def file(self, name, **bindings):
        """Writes a file of results and returns its path."""
        path = self.folder / name
        path.write_text(json.dumps({key: {'binding': n, 'subjects': []} for key, n in bindings.items()}))
        return path

    def test_an_assigned_binding_never_changes(self):
        """What stands in the output wins over every result, and an earlier result over a later one."""
        output = self.file('all.json', a=1)
        added = shards.merge(output, [self.file('1.json', a=2, b=3), self.file('2.json', b=4, c=5)])
        self.assertEqual({key: value['binding'] for key, value in json.loads(output.read_text()).items()},
                         {'a': 1, 'b': 3, 'c': 5})
        self.assertEqual(added, 2)

    def test_without_an_earlier_output(self):
        """The first run makes the file."""
        output = self.folder / 'all.json'
        shards.merge(output, [self.file('1.json', a=2)])
        self.assertEqual(json.loads(output.read_text())['a']['binding'], 2)

    def test_a_wrong_result_changes_nothing(self):
        """A result outside the 42 bindings stops the merge before anything is written."""
        output = self.file('all.json', a=1)
        with self.assertRaises(ValueError):
            shards.merge(output, [self.file('1.json', b=43)])
        self.assertEqual(list(json.loads(output.read_text())), ['a'])


if __name__ == '__main__':
    unittest.main()
