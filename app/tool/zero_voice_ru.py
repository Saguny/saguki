"""Pre-generates Zero's Russian voice into assets/zero/voice/ru/ (what is said and how it's split: zero_voice.py).

    pip install qwen-tts soundfile     # plus ffmpeg and a GPU with ~6 GB free
    python tool/zero_voice_ru.py MODEL [--only N] [--redo a.mp3,b.mp3]   # from app/; only (re)makes changed clips

MODEL is Qwen3-TTS-12Hz-1.7B-Base (Hugging Face id or folder). The voice is zero_ru_voice.wav next to this file:
it was designed from a written description with Qwen3-TTS VoiceDesign, it isn't a recording of anyone.
"""
import argparse, json, os, re, subprocess, sys, time

import numpy as np

import zero_voice as zv

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(zv.OUT, 'ru')
REF = os.path.join(HERE, 'zero_ru_voice.wav')
REF_TEXT = ('Ну здравствуй… Я тебя ждала. Не спеши. Дыши ровно и слушай меня. '
            'Осталось всего пять карточек, и они никуда от тебя не денутся. '
            'Вот так… Умница. А теперь — спать. Увидимся завтра.')
ONES = ['', 'один', 'два', 'три', 'четыре', 'пять', 'шесть', 'семь', 'восемь', 'девять', 'десять', 'одиннадцать', 'двенадцать',
        'тринадцать', 'четырнадцать', 'пятнадцать', 'шестнадцать', 'семнадцать', 'восемнадцать', 'девятнадцать']
TENS = ['', '', 'двадцать', 'тридцать', 'сорок', 'пятьдесят', 'шестьдесят', 'семьдесят', 'восемьдесят', 'девяносто']
HUNDREDS = ['', 'сто', 'двести', 'триста', 'четыреста', 'пятьсот', 'шестьсот', 'семьсот', 'восемьсот', 'девятьсот']


def words(n, feminine):  # 0..999 spelled out: "сорок две" карточки, but "сорок два" дня
    if n == 0:
        return 'ноль'
    a = n % 100
    out = [HUNDREDS[n // 100]] + ([ONES[a]] if a < 20 else [TENS[a // 10], ONES[a % 10]])
    if feminine:
        out[-1] = {'один': 'одна', 'два': 'две'}.get(out[-1], out[-1])
    return ' '.join(w for w in out if w)


def spoken(text):  # what the model gets to read
    text = re.sub(r'^(\d+) (\w+)$', lambda m: f"{words(int(m[1]), m[2].startswith('карт'))} {m[2]}", text)
    text = re.sub(r'[~]+', '.', text).replace('!!', '!').replace('??', '?').lstrip('…!?., ')
    text = text[:1].upper() + text[1:]
    return text if text[-1:] in '.!?…' else text + '.'


def finish(w, sr):  # trims, evens out the loudness
    w = np.asarray(w, np.float32)
    loud = np.flatnonzero(np.abs(w) > 0.012)
    if not len(loud):
        return w
    w = w[max(0, loud[0] - sr // 20):loud[-1] + sr // 8].copy()
    n = sr // 50
    rms = np.sqrt((w[:len(w) // n * n].reshape(-1, n) ** 2).mean(1))
    w *= 0.09 / max(np.sqrt((rms[rms > 0.02] ** 2).mean()) if (rms > 0.02).any() else 0.09, 1e-3)
    fade = min(len(w) // 4, sr // 100)
    w[:fade] *= np.linspace(0, 1, fade); w[-fade:] *= np.linspace(1, 0, fade)
    return np.tanh(w / 0.9) * 0.9


def main():
    ap = argparse.ArgumentParser(); ap.add_argument('model'); ap.add_argument('--only', type=int); ap.add_argument('--redo', default='')
    ap.add_argument('--seed', type=int, default=7); ap.add_argument('--batch', type=int, default=8); a = ap.parse_args()
    import torch
    from qwen_tts import Qwen3TTSModel
    os.makedirs(OUT, exist_ok=True)
    manifest, want = os.path.join(OUT, 'manifest.json'), zv.clips('ru')
    done = json.load(open(manifest, encoding='utf-8')) if os.path.exists(manifest) else {}
    redo = set(filter(None, a.redo.split(',')))
    todo = [f for f in want if f in redo or done.get(f) != want[f] or not os.path.exists(os.path.join(OUT, f))]
    todo.sort(key=lambda f: len(spoken(want[f])))  # similar lengths together: less padding
    if a.only:
        todo = todo[::max(1, len(todo) // a.only)][:a.only]
    if todo:
        m = Qwen3TTSModel.from_pretrained(a.model, device_map='cuda:0', dtype=torch.bfloat16, attn_implementation='sdpa')
        voice = m.create_voice_clone_prompt(ref_audio=REF, ref_text=REF_TEXT)
        torch.manual_seed(a.seed); start = time.time()
        for i in range(0, len(todo), a.batch):
            fs = todo[i:i + a.batch]; texts = [spoken(want[f]) for f in fs]
            ws, sr = m.generate_voice_clone(text=texts, language=['Russian'] * len(fs), voice_clone_prompt=voice * len(fs),
                                            max_new_tokens=60 + 3 * max(map(len, texts)))
            for f, w in zip(fs, ws):
                subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-f', 'f32le', '-ar', str(sr), '-ac', '1', '-i', '-', '-ar', '24000',
                                '-b:a', '48k', os.path.join(OUT, f)], input=finish(w, sr).astype('<f4').tobytes(), check=True)
                done[f] = want[f]
            json.dump({f: done[f] for f in sorted(done) if f in want}, open(manifest, 'w', encoding='utf-8'), ensure_ascii=False, indent=0)
            torch.cuda.empty_cache()
            print(f'{i + len(fs)}/{len(todo)} in {time.time() - start:.0f}s', flush=True)
    for f in set(os.listdir(OUT)) - set(want) - {'manifest.json'}:
        os.remove(os.path.join(OUT, f))
    print(f'{len(todo)} made, {len(want)} clips total')


if __name__ == '__main__':
    main()
