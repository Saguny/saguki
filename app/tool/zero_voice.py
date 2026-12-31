"""Pre-generates Zero's Chinese voice (Microsoft's Xiaoyi via edge-tts) into assets/zero/voice/.

    pip install edge-tts
    python tool/zero_voice.py          # from app/; only (re)makes clips whose text changed

Each line in assets/zero/lines.js is split around its number placeholders, e.g.
"还有{due张}在等你" -> sleepy_0_0.mp3 ("还有") + zhang_42.mp3 + sleepy_0_1.mp3 ("在等你"),
and index.html plays the pieces back to back. The split and the "is there anything to say"
test must match voiceClips() in index.html. {word} is a word you studied: every term in the starter
decks gets a clip, w_<fnv1a of the term>.mp3 (wordClip() in index.html); other words go unvoiced.
Russian (lines_ru.js -> voice/ru/) is split the same way, with "42 карточки" for zhang_42.mp3, but has another
voice: zero_voice_ru.py makes it from the clips() here.
"""
import asyncio, glob, json, os, re, sys, zipfile

VOICE = 'zh-CN-XiaoyiNeural'
LINES = {'zh': ('lines.js', 'LINES'), 'ru': ('lines_ru.js', 'LINES_RU')}
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets', 'zero')
OUT = os.path.join(ROOT, 'voice')
HOLE = re.compile(r'\{(?:(?:due|today|days|hour|did|yday)[张天点]|word)\}')
UNVOICED = ('notify_', 'reviewDone')  # read by the app, never spoken
SILENT = re.compile(r'[♡♪～~…！？!?。，、,.「」«»\s]')
NUMBERS = {'zhang': ('张', range(1000)), 'tian': ('天', range(100)), 'dian': ('点', range(24))}
RU = {'张': ('карточка', 'карточки', 'карточек'), '天': ('день', 'дня', 'дней'), '点': ('час', 'часа', 'часов')}


def counted(lang, n, unit):  # same as counted() in index.html
    if lang != 'ru':
        return f'{n}{unit}'
    a, b = n % 10, n % 100
    return f"{n} {RU[unit][0 if a == 1 and b != 11 else 1 if 2 <= a <= 4 and not 12 <= b <= 14 else 2]}"


def clips(lang):
    file, const = LINES[lang]
    src = open(os.path.join(ROOT, file), encoding='utf-8').read()
    head = f'\nconst {const} ='
    lines = json.loads(src[src.index(head) + len(head):src.rindex(';')])
    want = {}
    for pool, entries in lines.items():
        if pool.startswith(UNVOICED):
            continue
        for i, line in enumerate(entries):
            for k, part in enumerate(HOLE.split(line if lang == 'ru' else line[0])):
                if SILENT.sub('', part):
                    want[f'{pool}_{i}_{k}.mp3'] = re.sub('[♡♪«»]', '', part).strip().lstrip(' ,.:' if lang == 'ru' else ' ')
    for name, (unit, ns) in NUMBERS.items():
        for n in ns:
            want[f'{name}_{n}.mp3'] = counted(lang, n, unit)
        want[f'{name}_many.mp3'] = f'много {RU[unit][2]}' if lang == 'ru' else f'好多{unit}'
    if lang != 'zh':
        return want  # the starter decks are Chinese
    for deck in glob.glob(os.path.join(ROOT, '..', 'starter', '*.sgki')):
        for n in json.loads(zipfile.ZipFile(deck).read('saguki.json'))['tables']['notes']:
            want[f'w_{fnv(n["term"])}.mp3'] = n['term']
    return want


def fnv(s):  # FNV-1a over code points, same as wordClip() in index.html
    h = 0x811c9dc5
    for c in s:
        h = ((h ^ ord(c)) * 16777619) & 0xffffffff
    return f'{h:08x}'


async def main():
    import edge_tts  # here, so zero_voice_ru.py can use clips() without it
    os.makedirs(OUT, exist_ok=True)
    manifest_path = os.path.join(OUT, 'manifest.json')
    try:
        done = json.load(open(manifest_path, encoding='utf-8'))
    except FileNotFoundError:
        done = {}
    want = clips('zh')
    todo = [f for f, text in want.items() if done.get(f) != text or not os.path.exists(os.path.join(OUT, f))]
    gate = asyncio.Semaphore(8)

    async def make(f):
        async with gate:
            for attempt in range(4):
                try:
                    await edge_tts.Communicate(want[f], VOICE).save(os.path.join(OUT, f))
                    done[f] = want[f]
                    return
                except Exception as e:  # the free endpoint throttles now and then
                    if attempt == 3:
                        print('failed', f, e, file=sys.stderr)
                    await asyncio.sleep(2 ** attempt)

    await asyncio.gather(*(make(f) for f in todo))
    for f in set(os.listdir(OUT)) - set(want) - {'manifest.json', 'ru'}:
        os.remove(os.path.join(OUT, f))
        done.pop(f, None)
    json.dump({f: done[f] for f in sorted(done) if f in want}, open(manifest_path, 'w', encoding='utf-8'),
              ensure_ascii=False, indent=0)
    print(f'{len(todo)} made, {len(want)} clips total')


if __name__ == '__main__':
    asyncio.run(main())
