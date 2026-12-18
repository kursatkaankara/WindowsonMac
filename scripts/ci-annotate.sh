#!/usr/bin/env bash
# Derleme / test günlüğündeki hataları GitHub Actions açıklamalarına (annotation) çevirir.
# Kullanım: scripts/ci-annotate.sh <günlük-dosyası>
set -uo pipefail
LOG="${1:-build.log}"
[[ -f "$LOG" ]] || exit 0
WS="${GITHUB_WORKSPACE:-$(pwd)}"

encode() {
  # GitHub iş akışı komutları için %, CR ve LF kaçışları.
  local s="$1"
  s="${s//'%'/'%25'}"
  s="${s//$'\r'/'%0D'}"
  s="${s//$'\n'/'%0A'}"
  printf '%s' "$s"
}

# 1) Tüm hataların tek bir özet açıklaması (adım başına 10 açıklama sınırı var).
SUMMARY="$(grep -E "error:|error -|Test Case .* failed|XCTAssert|fatal error|Undefined symbol" "$LOG" \
  | sed "s|$WS/||g" | awk '!seen[$0]++' | head -80)"
if [[ -n "$SUMMARY" ]]; then
  echo "::error title=Hata özeti ($(basename "$LOG"))::$(encode "$SUMMARY")"
fi

# 2) Dosya / satır bilgili ilk hatalar.
grep -E "^/.*:[0-9]+:[0-9]+: error: " "$LOG" | awk '!seen[$0]++' | head -9 | while IFS= read -r line; do
  file="${line%%:*}"
  rest="${line#*:}"
  lno="${rest%%:*}"
  rest="${rest#*:}"
  col="${rest%%:*}"
  msg="${rest#*: error: }"
  rel="${file#"$WS"/}"
  echo "::error file=$rel,line=$lno,col=$col::$(encode "$msg")"
done
exit 0
