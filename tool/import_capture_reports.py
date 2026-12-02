#!/usr/bin/env python3
"""Turns in-app "This was wrong / A bank text was missed" reports into corpus
candidates.

  gh issue list -R <owner>/pulse-reports --search "Capture:" --state all \
      --json number,body --limit 200 > issues.json
  python3 tool/import_capture_reports.py issues.json

Reads the fenced `capture-sample` block of every issue (the app already masked
amounts, card digits and names), and appends new texts to
test/fixtures/capture/reported_candidates.json as
{"sender", "text", "kind", "issue"}. Review them, then add each to
tool/gen_capture_corpus.py with `src="reported"` and the right expectation
(log or ignore) and run the generator: the regression test then guards the fix.
"""
import json, pathlib, re, sys

OUT = pathlib.Path(__file__).parent.parent / "test/fixtures/capture/reported_candidates.json"
BLOCK = re.compile(r"```capture-sample\n(.*?)```", re.S)


def parse(body: str):
    m = BLOCK.search(body or "")
    if not m:
        return None
    fields = {}
    for line in m.group(1).splitlines():
        k, _, v = line.partition(": ")
        if k and v:
            fields[k.strip()] = v.strip()
    return fields if fields.get("text") else None


def main(path: str) -> int:
    issues = json.load(open(path))
    have = json.load(open(OUT)) if OUT.exists() else []
    seen = {c["text"] for c in have}
    added = 0
    for i in issues:
        f = parse(i.get("body", ""))
        if not f or f["text"] in seen:
            continue
        have.append({"sender": f.get("sender", "unknown"), "text": f["text"], "kind": f.get("kind", "missed"), "issue": i.get("number")})
        seen.add(f["text"])
        added += 1
    json.dump(have, open(OUT, "w"), indent=1, ensure_ascii=False)
    print(f"{added} new candidates, {len(have)} total -> {OUT}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
