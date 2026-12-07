"""Turns `flutter test --machine` output into GitHub annotations.

Each failing test becomes a `::error` annotation (name + error + trimmed
stack trace), readable through the GitHub API without access to the logs.
Exits 1 if any test failed or errored.
"""
import json
import sys


def escape(text: str) -> str:
    return text.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")


def main(path: str) -> int:
    tests = {}
    errors = {}
    failed = False
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line.startswith("{"):
                continue
            try:
                event = json.loads(line)
            except json.JSONDecodeError:
                continue
            kind = event.get("type")
            if kind == "testStart":
                t = event["test"]
                tests[t["id"]] = t
            elif kind == "print" and "testID" in event:
                # Flutter prints the actual exception details as print events.
                errors.setdefault(event["testID"], []).append(event.get("message", ""))
            elif kind == "error":
                errors.setdefault(event["testID"], []).append(
                    event.get("error", "") + "\n" + event.get("stackTrace", "")[:1500]
                )
            elif kind == "testDone" and event.get("result") != "success" and not (event.get("hidden") and event["testID"] not in errors):
                failed = True
                t = tests.get(event["testID"], {})
                name = t.get("name", "unknown test")
                detail = "\n".join(errors.get(event["testID"], []))[:6000]
                url = t.get("root_url") or t.get("url") or ""
                file = url.split("/test/", 1)[-1] if "/test/" in url else ""
                loc = f"file=test/{file}," if file else ""
                print(f"::error {loc}title={escape(name)}::{escape(detail or name)}")
            elif kind == "done" and not event.get("success", True):
                failed = True
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
