#!/usr/bin/env python3
"""Divides the podcasts without a binding into jobs for assign.py and unites the results of the jobs."""
import argparse
import json
import pathlib

import assign


def split(lists, known, size, most):
    """Returns the podcasts of every job.

    `lists` holds the podcasts of every language, the most popular first. Podcasts whose ID is in `known` are left out.
    There are at most `most` jobs with at most `size` podcasts each. When that is not enough for all, every language
    gets the same share, beginning with its most popular podcasts. Each job gets a mixture of all languages, so that all
    jobs need about the same time.
    """
    ranked = []
    for language, podcasts in lists.items():
        waiting = [podcast for podcast in podcasts if podcast['id'] not in known]
        ranked += [((place + 0.5) / len(waiting), language, place, podcast) for place, podcast in enumerate(waiting)]
    ranked.sort(key=lambda entry: entry[:3])
    chosen = [entry[3] for entry in ranked[:size * most]]
    jobs = -(-len(chosen) // size)
    return [chosen[job::jobs] for job in range(jobs)]


def merge(output, results):
    """Adds the results of the jobs to the output file and returns how many podcasts are new there.

    An assigned binding never changes: what stands in the output stays, and an earlier result wins over a later one.
    Raises ValueError for a binding that does not exist, before anything is written.
    """
    united = read(output) if output.exists() else {}
    before = len(united)
    for path in results:
        for key, result in read(path).items():
            if result['binding'] not in range(1, assign.BINDING_COUNT + 1):
                raise ValueError(f"{path}: {key} has the binding {result['binding']}")
            united.setdefault(key, result)
    assign.save(output, united)
    return len(united) - before


def read(path):
    """Returns the content of a JSON file."""
    return json.loads(path.read_text(encoding='utf-8'))


def main():
    """Runs one of the two commands."""
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    command = commands.add_parser('split', help='write 0.json, 1.json and so on, and print how many there are')
    command.add_argument('folder', type=pathlib.Path, help='existing folder for the lists of the jobs')
    command.add_argument('lists', type=pathlib.Path, nargs='+', help='lists of select_podcasts.py')
    command.add_argument('--known', type=pathlib.Path, nargs='+', required=True,
                         help='results that are already there')
    command.add_argument('--size', type=int, required=True, help='at most this many podcasts per job')
    command.add_argument('--most', type=int, required=True, help='at most this many jobs')
    command = commands.add_parser('merge', help='add results to a file without changing what is there')
    command.add_argument('output', type=pathlib.Path)
    command.add_argument('results', type=pathlib.Path, nargs='*')
    options = parser.parse_args()
    if options.command == 'merge':
        print(f'{merge(options.output, options.results)} new bindings')
        return
    known = {key for path in options.known for key in read(path)}
    jobs = split({path.stem: read(path) for path in options.lists}, known, options.size, options.most)
    for number, podcasts in enumerate(jobs):
        (options.folder / f'{number}.json').write_text(json.dumps(podcasts, ensure_ascii=False), encoding='utf-8')
    print(len(jobs))


if __name__ == '__main__':
    main()
