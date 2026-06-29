#!/usr/bin/env python3
"""Tail the elastic-sqli-demo access.log and ship lines to Elasticsearch.

OPTIONAL fallback shipper. The recommended path is the native Elastic Agent
Custom Logs integration (see ../elastic/). Use this only when you don't have an
Agent on the host. Indexes into data stream logs-sqli_demo.access-default
(under logs-*), which the SQLi detection rule queries.

Run with --backfill to send all existing lines once, or with --follow to stream
new lines live during the demo. Shipping is idempotent (stable per-line _id), so
re-running --backfill never creates duplicate alerts.

Required environment variables:
  ES_URL        e.g. https://<project>.es.<region>.gcp.elastic.cloud
  ES_API_KEY    base64 Elasticsearch API key with write access to logs-*
Optional:
  ACCESS_LOG    path to access.log (default: ./access.log next to this script)
"""
import argparse, json, re, sys, time, urllib.request, os, hashlib

ES = os.environ.get("ES_URL", "").rstrip("/")
KEY = os.environ.get("ES_API_KEY", "")
INDEX = "logs-sqli_demo.access-default"
LOGPATH = os.environ.get("ACCESS_LOG", os.path.join(os.path.dirname(os.path.abspath(__file__)), "access.log"))

if not ES or not KEY:
    sys.exit("Set ES_URL and ES_API_KEY environment variables. See module docstring.")

TS = re.compile(r"^\[([0-9T:\-]+Z)\]")
IP = re.compile(r"remote_addr=(\S+)")
EV = re.compile(r"event=(\w+)")

def doc_for(line):
    line = line.rstrip("\n")
    if not line.strip():
        return None
    m = TS.search(line)
    ts = m.group(1) if m else None
    ip = IP.search(line)
    ev = EV.search(line)
    d = {"message": line, "sqli": {"raw": line},
         "event": {"dataset": "sqli_demo.access", "module": "sqli_demo"}}
    if ts: d["@timestamp"] = ts
    if ip: d["source"] = {"ip": ip.group(1)}
    if ev: d["event"]["action"] = ev.group(1)
    return d

def bulk(docs):
    if not docs:
        return 0
    body = ""
    for d in docs:
        _id = hashlib.sha1(d["message"].encode()).hexdigest()
        body += json.dumps({"create": {"_id": _id}}) + "\n" + json.dumps(d) + "\n"
    req = urllib.request.Request(
        f"{ES}/{INDEX}/_bulk", data=body.encode(),
        headers={"Authorization": f"ApiKey {KEY}", "Content-Type": "application/x-ndjson"},
        method="POST")
    with urllib.request.urlopen(req, timeout=30) as r:
        res = json.load(r)
    # 409 = already shipped (idempotent dedup), not a real error
    errs = [i for i in res.get("items", []) if i.get("create", {}).get("status", 200) not in (200, 201, 409)]
    if errs:
        print("bulk errors:", json.dumps(errs[:2]), file=sys.stderr)
    return sum(1 for i in res.get("items", []) if i.get("create", {}).get("status") in (200, 201))

def backfill():
    with open(LOGPATH) as f:
        docs = [d for d in (doc_for(l) for l in f) if d]
    n = bulk(docs)
    print(f"backfilled {n} lines")

def follow():
    with open(LOGPATH) as f:
        f.seek(0, 2)  # end
        print("following for new lines... (Ctrl-C to stop)")
        while True:
            line = f.readline()
            if not line:
                time.sleep(0.5)
                continue
            d = doc_for(line)
            if d and bulk([d]):
                print("shipped:", d["message"][:90])

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--backfill", action="store_true")
    ap.add_argument("--follow", action="store_true")
    a = ap.parse_args()
    if a.backfill: backfill()
    if a.follow: follow()
    if not (a.backfill or a.follow): backfill()
