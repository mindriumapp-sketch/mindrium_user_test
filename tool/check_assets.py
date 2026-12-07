"""배포 전 실행: python3 tool/check_assets.py (프로젝트 루트 기준)."""

import json
import re
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
problems = set()
checked = set()
pubspec = (ROOT / "pubspec.yaml").read_text()
assets_section = pubspec.split("  assets:", 1)[1]
registrations = re.findall(r"^    - (.+?)\s*$", assets_section, re.MULTILINE)


def check(asset, source):
    checked.add(asset)
    if not (ROOT / asset).is_file():
        problems.add(f"{source}: 파일 없음: {asset}")
    elif not any(
        asset == entry
        or (entry.endswith("/") and str(Path(asset).parent) + "/" == entry)
        for entry in registrations
    ):
        problems.add(f"{source}: pubspec.yaml에 등록되지 않음: {asset}")


# 문자열과 주석을 함께 읽어 주석 속 경로를 검사에서 제외합니다.
tokens = re.compile(
    r"//[^\n]*|/\*.*?\*/|r?'(?:\\.|[^'\\])*'|r?\"(?:\\.|[^\"\\])*\"",
    re.DOTALL,
)
for file in (ROOT / "lib").rglob("*.dart"):
    for match in tokens.finditer(file.read_text()):
        token = match.group()
        if token.startswith(("//", "/*")):
            continue
        asset = token.removeprefix("r")[1:-1]
        if asset.startswith("assets/") and "$" not in asset and Path(asset).suffix:
            check(asset, f"{file.relative_to(ROOT)}:{match.start()}")


def check_json(value, source):
    if isinstance(value, str) and value.startswith("assets/"):
        check(value, source)
    elif isinstance(value, dict):
        for child in value.values():
            check_json(child, source)
    elif isinstance(value, list):
        for child in value:
            check_json(child, source)


for file in (ROOT / "assets").rglob("*.json"):
    check_json(json.loads(file.read_text()), str(file.relative_to(ROOT)))

# 런타임에 이름을 조합하는 캐릭터와 이완 파일도 검사합니다.
for character in range(1, 21):
    for suffix in ("", "_mid", "_last"):
        check(f"assets/image/character{character}{suffix}.png", "캐릭터 변화")

for week in range(1, 9):
    check(f"assets/relaxation/week{week}.mp3", "주차별 음원")
    check(f"assets/relaxation/cue_sheets/week{week}_cue_sheet.json", "주차별 안내")
for asset in ("week4_cue.mp3", "noti.mp3", "noti.riv"):
    check(f"assets/relaxation/{asset}", "이완 활동")

for entry in registrations:
    if not (ROOT / entry).exists():
        problems.add(f"pubspec.yaml: 파일 또는 폴더 없음: {entry}")

for file in (ROOT / "assets/education_data").glob("*.json"):
    check(str(file.relative_to(ROOT)), "교육 자료")

if problems:
    print("\n".join(sorted(problems)))
    sys.exit(1)
print(f"에셋 {len(checked)}개 검사 통과")
