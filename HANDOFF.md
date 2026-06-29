# Project handoff — Elastic SQLi Detection Demo

Read this top to bottom and you have everything needed to run, modify, redeploy,
demo, or finish shipping this project. Written for a fresh Claude Code session
(or a new engineer) with no prior context.

> **Secrets are NOT in this file or in git.** Connection details + API key live in
> `.demo-secrets.env` (git-ignored). If you received a transport bundle, that file
> is included; otherwise ask the owner for it. Load it with:
> `set -a; source .demo-secrets.env; set +a`

---

## 1. What this is

A customer-facing demo proving Elastic Security detects SQL injection in real time.
Built by Marcus Rodrigues (Elastic Solutions Architect). A deliberately vulnerable
PHP login app writes attempts to `access.log`; Elastic Agent ships that log; an
ingest pipeline enriches it; an ES|QL detection rule fires a High alert in ~60s.

**Lab only** — the app is intentionally insecure. Never expose it to the internet.

---

## 2. Repository layout

| Path | Purpose |
|------|---------|
| `index.html`, `login.php` | The vulnerable login app (PHP + SQLite). The unsafe query is `login.php` line ~58. |
| `ship_accesslog.py` | OPTIONAL fallback log shipper for hosts without an Elastic Agent. Reads `ES_URL` + `ES_API_KEY` from env. Idempotent (stable per-line `_id`). `--backfill` / `--follow`. |
| `presentation.html` | Self-contained slide deck (11 slides, keyboard nav). |
| `elastic/` | All Elastic-side config + `deploy.sh`/`teardown.sh`. See `elastic/README.md`. |
| `docs/demo-runbook.md` | Presenter script + troubleshooting. |
| `README.md` | Public-facing overview / quick start. |
| `.env.example` | Template for env vars. |
| `access.log`, `demo.db` | Runtime artifacts, created on first use, git-ignored. |

---

## 3. The vulnerability & attack

`login.php` interpolates user input into SQL:
```php
$sql = "SELECT id, username, display_name FROM users
        WHERE username = '$username' AND password = '$password'";
```
**Demo payload** — in the login form: Username `admin' --`, Password `anything` →
authenticates as admin, password check commented out.

Other triggering payloads: `' OR 1=1 --`, `' OR '1'='1' -- `,
`' UNION SELECT 1, username, password FROM users -- `.

---

## 4. Elastic deployment — current live state

Serverless **Security** project (Elastic Cloud):

| Thing | Value |
|------|-------|
| Project ref | `security-eb318e` (region `us-central1.gcp`) |
| ES endpoint | `https://security-eb318e.es.us-central1.gcp.elastic.cloud` |
| Kibana endpoint | `https://security-eb318e.kb.us-central1.gcp.elastic.cloud` |
| Kibana/Stack version | 9.5.0 (serverless) |
| Owner identity | Marcus Rodrigues (marcus.rodrigues@elastic.co) |
| Agent host shipping logs | `mac.localdomain` (Elastic Agent, online) |
| Agent policy | `df64ce7e-dc5e-474d-9311-5e6aeda7cd89` ("Agent policy 1") |
| Custom Logs integration | `sqli-demo-access-log`, package `log` 2.4.4, id `9d307624-0f59-4e0a-ac56-11341aa1340e` |
| Ingest enrichment | `logs@custom` pipeline, `set` copies `message` → `sqli.raw` (guarded to dataset `sqli_demo.access`) |
| Data stream | `logs-sqli_demo.access-default` |
| Detection rule | `SQL Injection Attempt - Demo Login App`, ES\|QL, High/73, id `ff77b2f4-cf83-4a8f-8927-a04fa8bb1d01`, `rule_id: sqli-demo-login-attempt` |

**All of the above is currently deployed and working.** A new submission to the app
produces a High alert within ~60s. Everything is also reproducible from `elastic/`
via `deploy.sh` on any deployment.

The agent (Filebeat) tails from end-of-file, so only NEW lines ship; existing
historical lines won't re-ship after a registry reset. To force a test, append a
line to `access.log` or submit the form again.

---

## 5. Key design decisions (don't undo these without reason)

1. **Keyword field, not `message`.** `message` is analyzed text; the standard
   analyzer strips SQL punctuation so `admin' --` → token `admin`, which would
   match legitimate admin logins. The rule matches `sqli.raw` (keyword) so the
   exact payload is preserved → no false positives on real logins.

2. **Enrichment in `logs@custom`.** The managed `logs@default-pipeline` calls
   `logs@custom` for every `logs-*` data stream. We add one `set` processor there,
   guarded by `if: ctx?.data_stream?.dataset == "sqli_demo.access"` so nothing else
   is affected.

3. **Fleet simplified format.** On serverless Kibana 9.x the verbose
   package-policy API fails for input packages (Custom Logs) with
   `Stream template not found, unable to find dataset`. The
   `POST /api/fleet/package_policies?format=simplified` endpoint works. `deploy.sh`
   already uses it.

4. **SIEM, not endpoint.** This detects via log analytics, not Elastic Defend.
   SQLi is application-layer; Defend sees process/file/network on the host but not
   the SQL payload. Frame the demo as "one platform across endpoint + SIEM."

---

## 6. Status & open tasks

- ✅ App, shipper, presentation, all Elastic config, docs — done.
- ✅ Git repo initialized, 1 commit on `main`, no secrets committed.
- ⏳ **Not pushed to GitHub yet.** No `gh` CLI / token / authorized SSH key was
  available on the original machine. Owner wants a **private** repo named
  `elastic-sqli-demo`. To finish:
  - `gh`: `gh repo create elastic-sqli-demo --private --source=. --push`
  - or token over HTTPS, or add `~/.ssh/id_ed25519.pub` to GitHub + `git remote add` + push.
  - Commit identity currently `Marcus Rodrigues <marcus.kitzberger@gmail.com>` —
    confirm before pushing.

---

## 7. How to run the demo (quick)

```sh
# 1. app
php -S 127.0.0.1:8080          # open http://127.0.0.1:8080/index.html

# 2. Elastic config (if not already deployed)
cd elastic
set -a; source ../.demo-secrets.env; set +a   # provides ELASTIC_API_KEY, ES_URL, AGENT_POLICY_ID, ...
./deploy.sh

# 3. attack: submit  admin' --  / anything  in the form
#    then Security -> Alerts, filter tag "SQL Injection" -> High alert in ~60s
```

No Agent on the host? Skip `AGENT_POLICY_ID` and run
`python3 ship_accesslog.py --follow` instead (needs `ES_URL` + `ES_API_KEY`).

Tear down with `elastic/teardown.sh`.

---

## 8. Verifying state with the API (handy snippets)

```sh
set -a; source .demo-secrets.env; set +a
# rule present?
curl -s "$KIBANA_URL/api/detection_engine/rules?rule_id=sqli-demo-login-attempt" \
  -H "Authorization: ApiKey $ELASTIC_API_KEY" -H 'kbn-xsrf: true' \
  -H 'elastic-api-version: 2023-10-31' | python3 -c 'import sys,json;d=json.load(sys.stdin);print(d.get("name"),d.get("enabled"))'
# data flowing?
curl -s "$ES_URL/logs-sqli_demo.access-default/_search?size=0" \
  -H "Authorization: ApiKey $ELASTIC_API_KEY" | python3 -c 'import sys,json;print(json.load(sys.stdin)["hits"]["total"])'
# alerts generated?
curl -s "$ES_URL/.alerts-security.alerts-default/_search?size=0" \
  -H "Authorization: ApiKey $ELASTIC_API_KEY" -H 'Content-Type: application/json' \
  -d '{"query":{"term":{"kibana.alert.rule.uuid":"ff77b2f4-cf83-4a8f-8927-a04fa8bb1d01"}}}' \
  | python3 -c 'import sys,json;print(json.load(sys.stdin)["hits"]["total"])'
```

---

## 9. API key privileges needed
- Elasticsearch: `manage_pipeline`, write to `logs-*`.
- Kibana: Security Detections (All), Fleet/Integrations (All).
The current `.demo-secrets.env` key was created in-deployment and named `demo`.
