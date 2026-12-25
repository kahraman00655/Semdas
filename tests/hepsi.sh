#!/bin/bash
# Bütün denemeler; hepsi geçerse 0 döner. Göndermeden önce çalıştır.  (PostgreSQL, Bun, Python Playwright ve Chrome gerekir)
set -eo pipefail
cd "$(dirname "$0")/.."; T=$(mktemp -d)
(cd web && bun build.ts)
tests/pg.sh; bun test tests/ 2>&1 | tee $T/k | tail -4; grep -q " 0 fail" $T/k
tests/pg.sh; bun tests/server.ts > $T/s 2>&1 & S=$!; trap 'kill $S' EXIT; sleep 3
python3 tests/e2e.py; kill $S; sleep 1; tests/pg.sh; bun tests/server.ts > $T/s 2>&1 & S=$!; sleep 3; python3 tests/yavas.py
for x in "acik 1" "koyu 1.3 mor"; do python3 tests/ekran.py $x | tail -1; done; for e in 320x568 360x400; do EKRAN=$e python3 tests/ekran.py acik | tail -1; done; python3 tests/maymun.py 1500 $RANDOM
