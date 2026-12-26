#!/usr/bin/env python3
"""Selects the active podcasts of every language from the weekly Podcast Index database for assign.py.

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
#: Code of ISO 639 for a podcast that names no usable language.
UNDETERMINED = 'und'
#: Old codes, codes with three letters, country codes and names that feeds use, with the usual code of the language.
LANGUAGE_ALIASES = {
    alias: code for code, aliases in {
        'ar': 'ara', 'da': 'dan', 'de': 'deu ger german', 'el': 'ell gre gr', 'en': 'eng english', 'es': 'spa sp spanish',
        'fi': 'fin', 'fr': 'fra fre french français', 'he': 'heb iw', 'hi': 'hin', 'hr': 'hrv', 'id': 'ind in indonesi',
        'it': 'ita', 'ja': 'jpn jp', 'jv': 'jw', 'ko': 'kor', 'nl': 'nld dut', 'no': 'nor nb nn norsk norwegia',
        'pl': 'pol', 'pt': 'por', 'ru': 'rus', 'sv': 'swe', 'ti': 'tigrinya', 'tl': 'tgl fil tagalog', 'tr': 'tur',
        'uk': 'ukr ua', 'vi': 'vie vn', 'yi': 'ji', 'zh': 'zho chi cmn', UNDETERMINED: 'mul zxx'}.items()
    for alias in aliases.split()}


def plain_text(text):
    """Returns the text without HTML tags and entities, with single spaces."""
    without_tags = re.sub(r'<[^>]*>', ' ', html.unescape(text))
    return ' '.join(html.unescape(without_tags).split())


def podcast_id(guid, url):
    """Returns the podcast:guid, or derives it from the feed address when the feed has none."""
    if guid.strip():
        return guid.strip().lower()
    return str(uuid.uuid5(GUID_NAMESPACE, re.sub(r'^[^:/?#]*://', '', url.strip()).rstrip('/')))


def language_code(text):
    """Returns the language code without region for the language of a feed, or UNDETERMINED when it names none."""
    found = re.match(r'[^\W\d_]+', (text or '').strip().lower())
    word = found.group() if found else ''
    if word in LANGUAGE_ALIASES:
        return LANGUAGE_ALIASES[word]
    return word if re.fullmatch('[a-z]{2,3}', word) else UNDETERMINED


def select(database):
    """Returns pairs of language code and active podcast, the most popular first.

    "Now" is the date of the newest feed update in the database, so that the same database always gives the same list.
    An episode dated in the future counts as a recent one.
    """
    now, = database.execute('SELECT max(lastUpdate) FROM podcasts').fetchone()
    rows = database.execute(
        f'''SELECT language, podcastGuid, url, title, description, {', '.join(CATEGORY_COLUMNS)} FROM podcasts
            WHERE dead = 0 AND title != '' AND trim(podcastGuid || url) != '' AND episodeCount >= :episodes
              AND newestItemPubdate > :since
            ORDER BY popularityScore DESC, newestItemPubdate DESC, id''',
        {'episodes': MINIMUM_EPISODES, 'since': now - ACTIVE_SECONDS})
    podcasts = {}
    for language, guid, url, title, description, *categories in rows:
        key = podcast_id(guid, url)
        if key not in podcasts:
            podcasts[key] = language_code(language), {
                'id': key, 'title': plain_text(title), 'categories': [c.capitalize() for c in categories if c],
                'description': plain_text(description)[:DESCRIPTION_LIMIT]}
    return podcasts.values()


def write_lists(database, folder, known):
    """Writes one JSON list per language and returns the number of podcasts per language, the largest first.

    Podcasts whose ID is in `known` are left out. Raises FileExistsError before anything is written when a list is
    already there.
    """
    lists = {}
    for language, podcast in select(database):
        if podcast['id'] not in known:
            lists.setdefault(language, []).append(podcast)
    paths = {language: folder / f'{language}.json' for language in lists}
    for path in paths.values():
        if path.exists():
            raise FileExistsError(path)
    for language, podcasts in lists.items():
        paths[language].write_text(json.dumps(podcasts, ensure_ascii=False, indent=1) + '\n', encoding='utf-8')
    return {language: len(lists[language]) for language in sorted(lists, key=lambda l: (-len(lists[l]), l))}


def main():
    """Writes the selected podcasts as the JSON lists that assign.py reads."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('database', type=pathlib.Path, help='unpacked SQLite file of the Podcast Index')
    parser.add_argument('folder', type=pathlib.Path, help='existing folder for one <language>.json each')
    parser.add_argument('--known', type=pathlib.Path, nargs='*', default=[], help='results of assign.py to leave out')
    options = parser.parse_args()
    known = {key for path in options.known for key in json.loads(path.read_text(encoding='utf-8'))}
    database = sqlite3.connect(f'{options.database.resolve().as_uri()}?mode=ro', uri=True)
    database.text_factory = lambda data: data.decode('utf-8', 'replace')
    try:
        counts = write_lists(database, options.folder, known)
    finally:
        database.close()
    for language, count in counts.items():
        print(f'{language} {count}')
    print(f'{sum(counts.values())} podcasts')


if __name__ == '__main__':
    main()
