import json, sys
r = json.load(sys.stdin)
assert r["schema"] == "restore-report/1", r["schema"]
assert r["result"] == "dry-run-ok", r["result"]
assert r["exit_code"] == 0, r["exit_code"]
