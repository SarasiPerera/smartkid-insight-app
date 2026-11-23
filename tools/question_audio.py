"""Generate / check the spoken Sinhala prompts for SmartKid Insight.

Run from the project root (the folder containing pubspec.yaml):

    python -m pip install edge-tts
    python tools/question_audio.py --check                 # list missing MP3s
    python tools/question_audio.py                         # generate missing MP3s
    python tools/question_audio.py --force                 # regenerate all
    python tools/question_audio.py --only word_04          # (re)make one prompt, to test settings
    python tools/question_audio.py --only let_             # (re)make every id starting with let_
    python tools/question_audio.py --rate=-35% --pitch=+8Hz  # slower / higher
    python tools/question_audio.py --voice si-LK-SameeraNeural   # male voice
    python tools/question_audio.py --no-pause              # no extra pauses

Default delivery is slow, slightly higher-pitched and paused, for young children.

Text spoken = `audioLabelSinhala` of each question in lib/data/activity_data.dart.
Output     = assets/audio/questions/<question id>.mp3

IMPORTANT: have a Sinhala-speaking teacher listen to all files (especially the
single-letter and shape/number prompts) before real data collection. If a
word is mispronounced, replace that MP3 with a human recording using the
same file name.
"""
import argparse
import asyncio
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "lib" / "data" / "activity_data.dart"
OUT = ROOT / "assets" / "audio" / "questions"


def unescape_dart(s: str) -> str:
    s = re.sub(r"\\u\{([0-9a-fA-F]+)\}", lambda m: chr(int(m.group(1), 16)), s)
    s = re.sub(r"\\u([0-9a-fA-F]{4})", lambda m: chr(int(m.group(1), 16)), s)
    return s.replace("\\'", "'").replace('\\"', '"')


def read_questions():
    src = DATA.read_text(encoding="utf-8")
    pairs = re.findall(
        r"QuestionItem\(\s*id:\s*'(\w+)'.*?audioLabelSinhala:\s*'((?:[^'\\]|\\.)*)'",
        src,
        re.S,
    )
    return [(qid, unescape_dart(text)) for qid, text in pairs]


def add_pauses(qid: str, text: str) -> str:
    """Add commas so the voice pauses between the important words.

    Letters:  "අ අකුර තෝරන්න"      -> "අ, අකුර, තෝරන්න"
    Others:   "මාළුවාගේ රූපය තෝරන්න" -> "මාළුවාගේ රූපය, තෝරන්න"
    """
    if qid.startswith("let_"):
        return ", ".join(text.split())
    suffix = " තෝරන්න"
    if text.endswith(suffix) and not text.endswith("," + suffix):
        return text[: -len(suffix)] + "," + suffix
    return text


async def generate(items, voice, rate, pitch, pause):
    import edge_tts

    OUT.mkdir(parents=True, exist_ok=True)
    for qid, text in items:
        target = OUT / f"{qid}.mp3"
        spoken = add_pauses(qid, text) if pause else text
        print(f"{qid}: {spoken}")
        await edge_tts.Communicate(
            spoken, voice, rate=rate, pitch=pitch
        ).save(str(target))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--voice", default="si-LK-ThiliniNeural")
    ap.add_argument("--rate", default="-30%", help="speech rate, e.g. -30%%")
    ap.add_argument("--pitch", default="+5Hz", help="voice pitch, e.g. +5Hz")
    ap.add_argument(
        "--pause",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="insert short pauses between words (use --no-pause to turn off)",
    )
    ap.add_argument(
        "--only",
        help="comma-separated question ids or id prefixes to (re)generate, "
        "e.g. word_04 or let_,col_",
    )
    args = ap.parse_args()

    questions = read_questions()
    if not questions:
        sys.exit("No questions found in lib/data/activity_data.dart")

    missing = [q for q in questions if not (OUT / f"{q[0]}.mp3").exists()]
    print(f"{len(questions)} questions, {len(missing)} missing an MP3")

    if args.check:
        for qid, text in missing:
            print(f"  missing: {qid}.mp3  ({text})")
        sys.exit(1 if missing else 0)

    if args.only:
        prefixes = tuple(x.strip() for x in args.only.split(",") if x.strip())
        todo = [q for q in questions if q[0].startswith(prefixes)]
    else:
        todo = questions if args.force else missing
    if not todo:
        print("Nothing to generate.")
        return
    asyncio.run(generate(todo, args.voice, args.rate, args.pitch, args.pause))
    print("Done. Run `flutter clean && flutter pub get`, then rebuild the app.")


if __name__ == "__main__":
    main()