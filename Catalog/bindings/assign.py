#!/usr/bin/env python3
"""Assigns every podcast a book binding that fits its subject.

A small language model, served locally by llama.cpp, names up to three subjects from subjects.json. The binding
follows from these subjects and from the fixed ID of the podcast. Assigned bindings never change, so podcasts that
already stand in the output file are skipped and an interrupted run continues where it stopped.
"""
import argparse
import concurrent.futures
import json
import pathlib
import re
import signal
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request

HERE = pathlib.Path(__file__).resolve().parent
BINDING_COUNT = 42
#: The renderer puts this before an ID when it chooses a binding by the ID alone.
RENDERER_PREFIX = 'playable-3135-'
#: Characters of title and description the model reads.
TITLE_LIMIT = 300
DESCRIPTION_LIMIT = 700
SAVE_INTERVAL = 50
#: Tokens for one question: the subject list, the text of the podcast and the answer.
CONTEXT_PER_QUESTION = 4096
START_TIMEOUT_S = 300
INSTRUCTION = (
    'Du ordnest Podcasts Themen zu. Themenliste:\n{subjects}\n\n'
    'Nenne wörtlich die ein bis drei Themen, die den Inhalt des Podcasts am genauesten treffen, das treffendste '
    'zuerst. Nimm das konkrete Fachgebiet vor allgemeinen Themen wie Plauderei. Passt nichts sicher oder sagt der '
    'Text zu wenig, antworte mit einer leeren Liste.')
#: The model begins every answer like this. Giving it the beginning saves time.
ANSWER_START = '```json\n{\n  "themen":'
#: Other names of subjects for the model. It begins with "Wirtschaft" for every podcast about business or money, and the
#: grammar then allowed only the history of the economy.
MODEL_NAMES = {
    'Unternehmen, Geld und Börse': 'Wirtschaft, Unternehmen, Geld und Börse',
    'Wirtschaftsgeschichte und Militär': 'Militär und Wirtschaftsgeschichte'}
SUBJECTS_BY_MODEL_NAME = {name: subject for subject, name in MODEL_NAMES.items()}


def fixed_number(text):
    """Returns the 32-bit number that follows from a fixed ID, the same as in the book renderer."""
    h = 2166136261
    for byte in text.encode():
        h = ((h ^ byte) * 16777619) & 0xFFFFFFFF
    h ^= h >> 15
    h = (h * 2246822519) & 0xFFFFFFFF
    return h ^ (h >> 13)


def load_subjects(path=HERE / 'subjects.json'):
    """Reads the subject list and returns the binding numbers of every subject and the set of broad subjects."""
    data = json.loads(path.read_text(encoding='utf-8'))
    numbers = {}
    for binding in data['bindings']:
        for subject in binding['subjects']:
            numbers.setdefault(subject, []).append(binding['number'])
    return numbers, set(data['broad'])


def choose_binding(podcast_id, subjects, numbers, broad):
    """Returns the binding number for a podcast.

    Every subject fits several bindings, and the fixed ID picks one of them, so that podcasts on the same subject do
    not all look alike. After a clear first subject only its own bindings count, after a broad one those of all named
    subjects. Without subjects the ID alone decides, exactly as in the renderer.
    """
    if not subjects:
        return fixed_number(RENDERER_PREFIX + podcast_id) % BINDING_COUNT + 1
    relevant = subjects if subjects[0] in broad else subjects[:1]
    named = list(dict.fromkeys(number for s in relevant for number in numbers[s]))
    return named[fixed_number(podcast_id + '-thema') % len(named)]


def model_name(subject):
    """Returns the name under which the model knows a subject."""
    return MODEL_NAMES.get(subject, subject)


def answer_grammar(numbers, broad):
    """Returns the grammar that continues ANSWER_START with listed subjects only.

    It ends the answer after a clear first subject, because `choose_binding` uses further ones only after a broad one.
    """
    clear = ' | '.join(json.dumps(model_name(s), ensure_ascii=False) for s in numbers if s not in broad)
    wide = ' | '.join(json.dumps(model_name(s), ensure_ascii=False) for s in numbers if s in broad)
    following = r'"\",\n    \""'
    return '\n'.join([
        rf'root ::= " []" | " [\n    \"" (clear "\"" | broad ({following} any ({following} any)?)? "\"\n")',
        f'clear ::= {clear}', f'broad ::= {wide}', 'any ::= clear | broad'])


def request_body(podcast, numbers, broad):
    """Returns the chat request for one podcast. The model continues the given beginning of its answer."""
    text = 'Titel: {}\nKategorien: {}\nBeschreibung: {}'.format(
        podcast['title'][:TITLE_LIMIT], ', '.join(podcast['categories']) or 'keine',
        podcast['description'][:DESCRIPTION_LIMIT] or 'keine')
    return {
        'messages': [
            {'role': 'system', 'content': INSTRUCTION.format(subjects='\n'.join('- ' + model_name(s) for s in numbers))},
            {'role': 'user', 'content': text},
            {'role': 'assistant', 'content': ANSWER_START}],
        'temperature': 0, 'max_tokens': 120, 'chat_template_kwargs': {'enable_thinking': False},
        'grammar': answer_grammar(numbers, broad)}


def named_subjects(text):
    """Returns the subjects in the answer of the model, without repetitions."""
    names = re.findall('"([^"]+)"', text[text.index('['):])
    return list(dict.fromkeys(SUBJECTS_BY_MODEL_NAME.get(name, name) for name in names))


def ask(base, podcast, numbers, broad):
    """Returns the subjects the model names for a podcast, best first and without repetitions.

    Raises urllib.error.HTTPError when the server refuses the question.
    """
    request = urllib.request.Request(base + '/v1/chat/completions',
                                     json.dumps(request_body(podcast, numbers, broad)).encode(),
                                     {'Content-Type': 'application/json'})
    with urllib.request.urlopen(request, timeout=300) as response:
        answer = json.load(response)
    return named_subjects(answer['choices'][0]['message']['content'])


def ask_or_skip(base, podcast, numbers, broad):
    """Returns the subjects like `ask`, or None when the server refuses this one podcast."""
    try:
        return ask(base, podcast, numbers, broad)
    except urllib.error.HTTPError as error:
        print(f"{podcast['id']} is left for the next run: {error}", file=sys.stderr)
        return None


def wait_until_ready(base, server):
    """Waits until the model is loaded. Raises RuntimeError when the server ends or needs too long."""
    end = time.monotonic() + START_TIMEOUT_S
    while time.monotonic() < end:
        if server.poll() is not None:
            raise RuntimeError(f'llama-server ended with code {server.returncode}')
        try:
            with urllib.request.urlopen(base + '/health', timeout=2):
                return
        except (urllib.error.URLError, OSError):
            time.sleep(0.5)
    raise RuntimeError('llama-server did not become ready')


def save(path, results):
    """Writes the results in one step, so that an interrupted run never leaves half a file."""
    partial = path.with_suffix('.partial')
    partial.write_text(json.dumps(results, ensure_ascii=False, indent=1) + '\n', encoding='utf-8')
    partial.replace(path)


def main():
    """Runs the assignment for all podcasts of the input file that have no binding yet."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('podcasts', type=pathlib.Path, help='JSON list with id, title, categories, description')
    parser.add_argument('output', type=pathlib.Path, help='JSON object from podcast ID to binding and subjects')
    parser.add_argument('--model', type=pathlib.Path, required=True, help='GGUF file of the language model')
    parser.add_argument('--server', default='llama-server', help='llama-server program')
    parser.add_argument('--port', type=int, default=18766)
    parser.add_argument('--parallel', type=int, default=1, help='questions the model answers at the same time')
    parser.add_argument('--limit', type=int, help='at most this many podcasts in one run')
    options = parser.parse_args()

    numbers, broad = load_subjects()
    results = json.loads(options.output.read_text(encoding='utf-8')) if options.output.exists() else {}
    podcasts = [p for p in json.loads(options.podcasts.read_text(encoding='utf-8')) if p['id'] not in results]
    podcasts = podcasts[:options.limit]
    if not podcasts:
        print('Every podcast already has a binding.')
        return

    with socket.socket() as probe:
        if probe.connect_ex(('127.0.0.1', options.port)) == 0:
            sys.exit(f'Port {options.port} is in use, perhaps by a server with another model.')
    # A terminated run ends like a finished one: it saves its results and stops the server.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))

    base = f'http://127.0.0.1:{options.port}'
    server = subprocess.Popen(
        [options.server, '--host', '127.0.0.1', '--port', str(options.port), '-m', str(options.model),
         '-c', str(CONTEXT_PER_QUESTION * options.parallel), '-np', str(options.parallel), '--jinja', '--reasoning-budget', '0'],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    pool = concurrent.futures.ThreadPoolExecutor(options.parallel)
    try:
        started = time.monotonic()
        wait_until_ready(base, server)
        loaded = time.monotonic()
        answers = pool.map(lambda podcast: ask_or_skip(base, podcast, numbers, broad), podcasts)
        for count, (podcast, subjects) in enumerate(zip(podcasts, answers), 1):
            if subjects is None:
                continue
            binding = choose_binding(podcast['id'], subjects, numbers, broad)
            results[podcast['id']] = {'binding': binding, 'subjects': subjects}
            print(f"{podcast['title']}: {binding}, {subjects}", flush=True)
            if count % SAVE_INTERVAL == 0:
                save(options.output, results)
        print(f'Loading {loaded - started:.1f} s, {(time.monotonic() - loaded) / len(podcasts):.2f} s per podcast')
    finally:
        pool.shutdown(cancel_futures=True)
        save(options.output, results)
        server.terminate()
        server.wait()


if __name__ == '__main__':
    main()
