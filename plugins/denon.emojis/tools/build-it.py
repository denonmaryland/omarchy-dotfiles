"""Rebuild it.json from CLDR common/{annotations,annotationsDerived}/it.xml."""
import argparse
import json
from pathlib import Path
import xml.etree.ElementTree as ET

BASE = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("annotations", type=Path)
    parser.add_argument("derived", type=Path)
    args = parser.parse_args()
    names, words = {}, {}
    for source in (args.annotations, args.derived):
        for entry in ET.parse(source).iter("annotation"):
            text = entry.text
            if not text or text == "↑↑↑":
                continue
            key = entry.attrib["cp"].replace("\ufe0f", "")
            if entry.get("type") == "tts":
                names[key] = text[:1].upper() + text[1:]
            else:
                words[key] = " ".join(text.split(" | "))

    # Keep one line per entry, in the same order as the English picker.
    lines = []
    for row in json.loads((BASE / "emoji-data.json").read_text(encoding="utf-8")):
        emoji = row["e"]
        key = emoji.replace("\ufe0f", "")
        if key in names:
            pair = [names[key], words.get(key, "")]
            lines.append("  " + json.dumps({emoji: pair}, ensure_ascii=False)[1:-1])
    (BASE / "it.json").write_text("{\n" + ",\n".join(lines) + "\n}\n", encoding="utf-8")


if __name__ == "__main__":
    main()
