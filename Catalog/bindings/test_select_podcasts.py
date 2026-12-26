"""Tests for the selection from the Podcast Index database, on a small database in memory."""
import json
import pathlib
import sqlite3
import tempfile
import unittest

import select_podcasts

NOW = 1_800_000_000
DAY = 24 * 3600


def database(*podcasts):
    """Returns a database with the given podcasts, each a dictionary of the columns that differ from the default."""
    default = {'podcastGuid': '', 'url': 'https://example.com/feed', 'title': 'Title', 'description': '',
               'language': 'de', 'dead': 0, 'episodeCount': 3, 'newestItemPubdate': NOW - DAY, 'lastUpdate': NOW,
               'popularityScore': 0, **dict.fromkeys(select_podcasts.CATEGORY_COLUMNS, '')}
    connection = sqlite3.connect(':memory:')
    connection.execute(f"CREATE TABLE podcasts (id INTEGER PRIMARY KEY, {', '.join(default)})")
    for podcast in podcasts:
        row = {**default, **podcast}
        connection.execute(f"INSERT INTO podcasts ({', '.join(row)}) VALUES ({', '.join('?' * len(row))})",
                           list(row.values()))
    return connection


class SelectTests(unittest.TestCase):
    """Which podcasts are taken, and in which form."""

    def select(self, *podcasts):
        """Returns what is selected from the given podcasts."""
        connection = database(*podcasts)
        self.addCleanup(connection.close)
        return list(select_podcasts.select(connection))

    def titles(self, *podcasts):
        """Returns the titles that are selected from the given podcasts."""
        return [podcast['title'] for _, podcast in self.select(*podcasts)]

    def test_every_language(self):
        """Every podcast comes with its language, also one that names none."""
        found = self.select({'podcastGuid': 'a', 'language': 'DE-at'}, {'podcastGuid': 'b', 'language': 'pt-BR'},
                            {'podcastGuid': 'c', 'language': None})
        self.assertEqual({podcast['id']: language for language, podcast in found}, {'a': 'de', 'b': 'pt', 'c': 'und'})

    def test_one_podcast_in_two_languages_counts_once(self):
        """The most popular entry decides the language as well."""
        found = self.select({'podcastGuid': 'a', 'language': 'en'},
                            {'podcastGuid': 'A', 'language': 'fr', 'popularityScore': 5})
        self.assertEqual([language for language, _ in found], ['fr'])

    def test_language_code(self):
        """Regions, old codes, three letters and names all lead to one code. Everything else counts as undetermined."""
        for text, code in {'de': 'de', 'DE-at': 'de', 'de_CH': 'de', ' en-us, d': 'en', 'den': 'den', 'iw': 'he',
                           'nb-NO': 'no', 'zh-Hant': 'zh', 'cmn-CN': 'zh', 'ger-DE': 'de', 'eng': 'en',
                           'français': 'fr', 'english': 'en', '': 'und', None: 'und', '#': 'und', 'notselec': 'und',
                           'null': 'und', '../x': 'und'}.items():
            with self.subTest(text=text):
                self.assertEqual(select_podcasts.language_code(text), code)

    def test_only_active(self):
        """Ended, dead and very short podcasts are left out."""
        self.assertEqual(self.titles({'title': 'old', 'podcastGuid': 'a', 'newestItemPubdate': NOW - 366 * DAY},
                                     {'title': 'dead', 'podcastGuid': 'b', 'dead': 1},
                                     {'title': 'short', 'podcastGuid': 'c', 'episodeCount': 2},
                                     {'title': 'active', 'podcastGuid': 'd'}), ['active'])

    def test_listed_twice_counts_once(self):
        """The most popular and then most recent entry of a podcast wins."""
        self.assertEqual(self.titles({'title': 'older', 'podcastGuid': 'A', 'newestItemPubdate': NOW - 9 * DAY},
                                     {'title': 'newer', 'podcastGuid': 'a'}), ['newer'])

    def test_plain_text(self):
        """Tags and entities disappear, also those that were escaped twice."""
        self.assertEqual(select_podcasts.plain_text('<p>Kaffee &amp;amp; Kuchen</p>\n&lt;b&gt;live'),
                         'Kaffee & Kuchen live')

    def test_derived_id(self):
        """The example of the podcast:guid specification."""
        self.assertEqual(select_podcasts.podcast_id('', 'https://mp3s.nashownotes.com/pc20rss.xml'),
                         '917393e3-1b1e-5cef-ace4-edaa54e1f810')

    def test_derived_id_drops_any_scheme(self):
        """The renderer drops every scheme as well, such as `feed+https`."""
        self.assertEqual(select_podcasts.podcast_id('', 'feed+https://mp3s.nashownotes.com/pc20rss.xml/'),
                         '917393e3-1b1e-5cef-ace4-edaa54e1f810')

    def test_without_guid_and_address(self):
        """Nothing identifies such a podcast, so it is left out."""
        self.assertEqual(self.titles({'url': ' '}), [])


class FileTests(unittest.TestCase):
    """The files of a whole run."""

    def setUp(self):
        """Makes an empty directory."""
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = pathlib.Path(folder.name)

    def test_one_file_per_language_without_known_podcasts(self):
        """A podcast that already has a binding is left out."""
        connection = database({'podcastGuid': 'a'}, {'podcastGuid': 'b'}, {'podcastGuid': 'c', 'language': 'en'})
        self.addCleanup(connection.close)
        self.assertEqual(select_podcasts.write_lists(connection, self.folder, {'a'}), {'de': 1, 'en': 1})
        self.assertEqual({path.name: [p['id'] for p in json.loads(path.read_text())] for path in self.folder.iterdir()},
                         {'de.json': ['b'], 'en.json': ['c']})

    def test_an_existing_list_stays(self):
        """A list from an earlier run is never overwritten, and nothing else is written then."""
        (self.folder / 'en.json').write_text('old')
        connection = database({'podcastGuid': 'a'}, {'podcastGuid': 'c', 'language': 'en'})
        self.addCleanup(connection.close)
        with self.assertRaises(FileExistsError):
            select_podcasts.write_lists(connection, self.folder, set())
        self.assertEqual([path.read_text() for path in self.folder.iterdir()], ['old'])


if __name__ == '__main__':
    unittest.main()
