#!/usr/bin/env python3
"""Selects the active podcasts of one language from the weekly Podcast Index database for assign.py.

Active means at least three episodes and one within the last twelve months. A podcast that is listed several times
counts once, with its most popular and then most recent feed.
"""
import argparse
import html
import json
import pathlib
import re
import sqlite3
import uuid

#: Namespace of the open rule that derives a podcast:guid from the feed address.
GUID_NAMESPACE = uuid.UUID('ead4c236-bf58-58c6-a2c6-a6b28d128cb6')
MINIMUM_EPISODES = 3
ACTIVE_SECONDS = 365 * 24 * 3600
#: assign.py reads fewer characters, the rest would only enlarge the file.
DESCRIPTION_LIMIT = 1000
CATEGORY_COLUMNS = [f'category{n}' for n in range(1, 11)]


def plain_text(text):
    """Returns the text without HTML tags and entities, with single spaces."""
    without_tags = re.sub(r'<[^>]*>', ' ', html.unescape(text))
    return ' '.join(html.unescape(without_tags).split())


def podcast_id(guid, url):
    """Returns the podcast:guid, or derives it from the feed address when the feed has none."""
    if guid.strip():
        return guid.strip().lower()
    return str(uuid.uuid5(GUID_NAMESPACE, re.sub(r'^[^:/?#]*://', '', url.strip()).rstrip('/')))


def select(database, language):
    """Returns the active podcasts of a language, the most popular first.

    "Now" is the date of the newest feed update in the database, so that the same database always gives the same list.
    An episode dated in the future counts as a recent one.
    """
    now, = database.execute('SELECT max(lastUpdate) FROM podcasts').fetchone()
    rows = database.execute(
        f'''SELECT podcastGuid, url, title, description, {', '.join(CATEGORY_COLUMNS)} FROM podcasts
            WHERE (lower(language) = :language OR lower(language) LIKE :language || '-%'
                   OR lower(language) LIKE :language || '\\_%' ESCAPE '\\')
              AND dead = 0 AND title != '' AND trim(podcastGuid || url) != '' AND episodeCount >= :episodes AND newestItemPubdate > :since
            ORDER BY popularityScore DESC, newestItemPubdate DESC, id''',
        {'language': language.lower(), 'episodes': MINIMUM_EPISODES, 'since': now - ACTIVE_SECONDS})
    podcasts = {}
    for guid, url, title, description, *categories in rows:
        podcasts.setdefault(podcast_id(guid, url), {
            'title': plain_text(title), 'categories': [c.capitalize() for c in categories if c],
            'description': plain_text(description)[:DESCRIPTION_LIMIT]})
    return [{'id': key, **podcast} for key, podcast in podcasts.items()]


def main():
    """Writes the selected podcasts as the JSON list that assign.py reads."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('database', type=pathlib.Path, help='unpacked SQLite file of the Podcast Index')
    parser.add_argument('output', type=pathlib.Path, help='JSON list with id, title, categories, description')
    parser.add_argument('--language', default='de', help='language code without region')
    options = parser.parse_args()
    database = sqlite3.connect(f'{options.database.resolve().as_uri()}?mode=ro', uri=True)
    database.text_factory = lambda data: data.decode('utf-8', 'replace')
    try:
        podcasts = select(database, options.language)
    finally:
        database.close()
    options.output.write_text(json.dumps(podcasts, ensure_ascii=False, indent=1) + '\n', encoding='utf-8')
    print(f'{len(podcasts)} podcasts')


if __name__ == '__main__':
    main()
