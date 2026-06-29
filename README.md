# Elastic Security — SQL Injection Detection Demo

A complete, self-contained demo that shows how Elastic Security detects a SQL
injection attack in real time — from a deliberately vulnerable login app, through
native log shipping with Elastic Agent, to a high-severity alert in the SOC in
about **60 seconds**.

> ⚠️ **Lab use only.** The web app is intentionally vulnerable. Run it on an
> isolated demo host or local VM. Never expose it to the internet.

---

## What's in here

```
elastic-sqli-demo/
├── index.html               # Vulnerable login form
├── login.php                # Vulnerable PHP handler (SQLite) — the demo target
├── ship_accesslog.py        # OPTIONAL fallback log shipper (when no Agent on host)
├── presentation.html        # Self-contained slide deck explaining the demo
├── elastic/                 # ALL Elastic-side configuration (reproducible)
│   ├── README.md            # Deep-dive on the detection design + how to deploy
│   ├── ingest-pipeline-logs-custom.json
│   ├── detection-rule.json
│   ├── fleet-custom-logs-integration.json
│   ├── deploy.sh            # Idempotent: creates pipeline + rule + integration
│   └── teardown.sh
└── docs/
    └── demo-runbook.md      # Step-by-step script for running the demo live
```

Runtime artifacts (`access.log`, `demo.db`) are created on first use and are
git-ignored.

---

## The vulnerability

`login.php` builds its SQL by string interpolation — user input becomes query
logic:

```php
$sql = "SELECT id, username, display_name FROM users
        WHERE username = '$username' AND password = '$password'";
```

Submitting username `admin' --` rewrites the query to authenticate as `admin`
and comment out the password check → **login bypass with no credentials**.

---

## How detection works

```
login.php → access.log → Elastic Agent (Custom Logs) → logs@default-pipeline
        → logs@custom (adds sqli.raw keyword) → logs-sqli_demo.access-default
        → ES|QL detection rule (every 60s) → High alert in Security
```

The rule matches a **keyword** copy of the raw line (`sqli.raw`) so SQL
punctuation is preserved and legitimate logins never fire. Full rationale and the
ES|QL query are in [`elastic/README.md`](elastic/README.md).

This is **SIEM detection** (log analytics), not endpoint blocking — a SQLi payload
is application-layer, so Elastic Defend on the host sees the process/file activity
but not the malicious SQL. The story is "one platform across endpoint + SIEM."

---

## Quick start

### 1. Run the app
```sh
php -S 127.0.0.1:8080
# open http://127.0.0.1:8080/index.html
# valid login: admin / Password123!
```

### 2. Deploy the Elastic configuration
```sh
cd elastic
export ELASTIC_API_KEY='<base64 api key>'
export ES_URL='https://<project>.es.<region>.gcp.elastic.cloud'
export AGENT_POLICY_ID='<agent policy id>'   # enables native Agent shipping
export ACCESS_LOG_PATH="$HOME/elastic-sqli-demo/access.log"
./deploy.sh
```

No Elastic Agent on the host? Omit `AGENT_POLICY_ID` and use the fallback shipper:
```sh
export ES_URL='https://<project>.es.<region>.gcp.elastic.cloud'
export ES_API_KEY='<base64 api key>'
python3 ship_accesslog.py --follow      # live; or --backfill for existing lines
```

### 3. Attack and detect
In the form submit `Username: admin' --`, `Password: anything`, then open
**Security → Alerts** and filter on tag `SQL Injection`. A High alert appears
within ~60s.

See [`docs/demo-runbook.md`](docs/demo-runbook.md) for the full presenter script.

---

## Attack payloads (all trigger the rule)

| Payload (Username field) | Demonstrates |
|--------------------------|--------------|
| `admin' --` | Targeted admin account bypass |
| `' OR 1=1 --` | Generic always-true bypass |
| `' OR '1'='1' -- ` | Classic tautology (trailing space) |
| `' UNION SELECT 1, username, password FROM users -- ` | Credential extraction |

---

## Credentials

The seeded valid account is `admin` / `Password123!` (created automatically on
first login attempt).

---

## Security notes

- No secrets are committed. API keys are supplied via environment variables only.
- The vulnerable query pattern in `login.php` is intentional — **do not** copy it
  into real code.
- Tear everything down with `elastic/teardown.sh` when finished.
