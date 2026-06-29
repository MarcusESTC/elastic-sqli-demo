# Elastic Security configuration

Everything required on the Elastic side to turn the vulnerable app's logs into a
high-severity SQL injection alert. All of it is reproducible from this folder.

## Components

| File | What it is | API target |
|------|-----------|------------|
| `ingest-pipeline-logs-custom.json` | `logs@custom` enrichment — copies the raw log line into the `sqli.raw` **keyword** field (scoped to the `sqli_demo.access` dataset only) | `PUT {ES}/_ingest/pipeline/logs@custom` |
| `detection-rule.json` | ES\|QL detection rule (High / risk 73, MITRE T1190) matching SQLi signatures on `sqli.raw` | `POST {KIBANA}/api/detection_engine/rules` |
| `fleet-custom-logs-integration.json` | Elastic Agent **Custom Logs** integration that tails `access.log` and ships it natively | `POST {KIBANA}/api/fleet/package_policies?format=simplified` |
| `deploy.sh` / `teardown.sh` | Idempotent create / remove for all of the above | — |

## Why the design looks the way it does

**Why a keyword field (`sqli.raw`) instead of matching `message`?**
The default `message` field is analyzed text. The standard analyzer strips SQL
punctuation, so `admin' --` collapses to the token `admin` and would match
*legitimate* admin logins — noisy false positives. Matching a **keyword** copy
preserves the exact payload (quotes, dashes, spaces), so the rule fires only on
real injection attempts.

**Why the enrichment lives in `logs@custom`.**
The managed `logs@default-pipeline` (applied to every `logs-*` data stream)
calls `logs@custom` if it exists. We add one guarded `set` processor there. The
`if: ctx?.data_stream?.dataset == "sqli_demo.access"` condition means **no other
data stream is affected**. This makes both Agent-shipped and script-shipped docs
carry `sqli.raw` automatically.

**Why ES|QL.**
`LIKE` substring matching on a keyword field, with `TO_LOWER` for
case-insensitivity, expresses the detection cleanly and is easy to demo/extend.

**Why the simplified Fleet format.**
On serverless Kibana 9.x the standard (verbose) package-policy body fails for
*input packages* like Custom Logs with `Stream template not found, unable to find
dataset`. The `?format=simplified` endpoint compiles correctly. (See the comment
in `fleet-custom-logs-integration.json`.)

## Data flow

```
login.php → access.log → Elastic Agent (Custom Logs) → logs@default-pipeline
        → logs@custom (adds sqli.raw) → logs-sqli_demo.access-default
        → ES|QL detection rule (every 60s) → High alert in Security
```

## Deploy

```sh
export ELASTIC_API_KEY='<base64 api key>'
export ES_URL='https://<project>.es.<region>.gcp.elastic.cloud'
# optional — enables NATIVE agent shipping instead of the fallback script:
export AGENT_POLICY_ID='<your agent policy id>'
export ACCESS_LOG_PATH="$HOME/elastic-sqli-demo/access.log"

./deploy.sh
```

`KIBANA_URL` is derived from `ES_URL` automatically (`.es.` → `.kb.`); override it
if your endpoints don't follow that pattern.

### Finding your `AGENT_POLICY_ID`
Kibana → **Fleet → Agents** → click the host running the demo → note its policy,
or:
```sh
curl -s "$KIBANA_URL/api/fleet/agents?perPage=50" \
  -H "Authorization: ApiKey $ELASTIC_API_KEY" -H 'kbn-xsrf: true' \
  -H 'elastic-api-version: 2023-10-31' \
| python3 -c 'import sys,json;[print(a["local_metadata"]["host"]["hostname"],a["policy_id"]) for a in json.load(sys.stdin)["items"]]'
```

## Required API key privileges
- Elasticsearch: `manage_pipeline` (ingest pipelines), write to `logs-*`.
- Kibana: Security → Detections (All), Fleet/Integrations (All).

## Teardown
```sh
export ELASTIC_API_KEY=...; export ES_URL=...
./teardown.sh
```

## Reference: live values from the demo deployment
These were the concrete IDs when this demo was built (yours will differ):

- Serverless project (Security): `security-eb318e` (`us-central1.gcp`)
- Agent policy used: `df64ce7e-dc5e-474d-9311-5e6aeda7cd89` ("Agent policy 1")
- Host shipping logs: `mac.localdomain` (Elastic Agent, online)
- Detection rule id: `ff77b2f4-cf83-4a8f-8927-a04fa8bb1d01` (`rule_id: sqli-demo-login-attempt`)
- Data stream: `logs-sqli_demo.access-default`
