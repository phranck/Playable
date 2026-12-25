"""Tests for the selection from the Podcast Index database, on a small database in memory."""
import sqlite3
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

    def titles(self, *podcasts, language='de'):
        """Returns the titles that are selected from the given podcasts."""
        connection = database(*podcasts)
        self.addCleanup(connection.close)
        return [p['title'] for p in select_podcasts.select(connection, language)]

    def test_language_with_and_without_region(self):
        """Regions belong to the language, other languages with the same beginning do not."""
        codes = ['de', 'DE-at', 'de_CH', 'den', 'en']
        found = self.titles(*({'title': code, 'podcastGuid': code, 'language': code} for code in codes))
        self.assertEqual(set(found), {'de', 'DE-at', 'de_CH'})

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


if __name__ == '__main__':
    unittest.main()
