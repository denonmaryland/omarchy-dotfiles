"""Test Pebble language files and the helper without changing the desktop."""
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
PLUGINS = ROOT / "plugins"


class LocalizationTests(unittest.TestCase):
    def test_literal_labels(self):
        labels = json.loads((PLUGINS / "denon.bar/i18n/it.json").read_text())
        literal = re.compile(r'\bPebbleText\.t\(("(?:[^"\\]|\\.)*")')
        for path in PLUGINS.rglob("*.qml"):
            for key in literal.findall(path.read_text()):
                self.assertTrue(labels.get(json.loads(key)), (path, key))
        for key, value in labels.items():
            self.assertCountEqual(re.findall(r"%\d+", key), re.findall(r"%\d+", value), key)

    def test_emoji_names(self):
        base = PLUGINS / "denon.emojis"
        names = json.loads((base / "it.json").read_text())
        entries = json.loads((base / "emoji-data.json").read_text())
        self.assertEqual(set(names), {row["e"] for row in entries})
        for name, keywords in names.values():
            self.assertTrue(name)
            self.assertIsInstance(keywords, str)

    def test_language_command(self):
        with tempfile.TemporaryDirectory() as directory:
            tmp = Path(directory)
            for name in ("omarchy", "hyprctl"):
                command = tmp / name
                command.write_text(
                    '#!/bin/bash\n'
                    'echo "${0##*/} $*" >> "$LOG"\n'
                    'if [[ "$*" == language ]]; then echo en; fi\n'
                )
                command.chmod(0o755)
            log = tmp / "log"
            env = dict(os.environ, PATH=directory, LOG=str(log))
            helper = ROOT / "local/bin/pebble-language"
            self.assertEqual(subprocess.run([helper, "invalid"], env=env).returncode, 2)
            self.assertFalse(log.exists())
            subprocess.run([helper, "en"], env=env, check=True)
            self.assertEqual(log.read_text().splitlines(), ["omarchy language"])
            log.write_text("")
            subprocess.run([helper, "it"], env=env, check=True)
            self.assertEqual(log.read_text().splitlines(), [
                "omarchy language", "omarchy language it", "hyprctl reload"
            ])
