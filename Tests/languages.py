import json, re
from pathlib import Path

data = json.loads(Path("Languages.json").read_text(encoding="utf-8"))
for key, row in data.items():
    assert set(row) == {"en", "de", "fr"}, key
    for lang, text in row.items():
        assert text.strip() and not re.search("[а-яА-ЯёЁ]", text), (key,lang)
        assert sorted(re.findall(r"{\d+}", key)) == sorted(re.findall(r"{\d+}", text)), (key,lang)
for source in Path("Source").glob("*.swift"):
    for key in re.findall(r'\bL\("([^"]+)"',source.read_text()):
        assert key in data, (source, key)
print("PASS UI language catalog, placeholders and literal keys", len(data))
