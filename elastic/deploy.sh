#!/usr/bin/env bash
#
# Deploy all Elastic-side configuration for the SQLi detection demo.
# Idempotent: safe to re-run.
#
# Required env vars:
#   ELASTIC_API_KEY   base64 API key with privileges for Kibana detections,
#                     Fleet, and Elasticsearch ingest pipelines.
#   ES_URL            https://<project>.es.<region>.cloud  (Elasticsearch endpoint)
# Optional:
#   KIBANA_URL        Kibana endpoint. If unset, derived from ES_URL (.es. -> .kb.)
#   AGENT_POLICY_ID   If set, also creates the Fleet Custom Logs integration on
#                     this agent policy (native log shipping).
#   ACCESS_LOG_PATH   Absolute path to access.log on the Agent host
#                     (default: $HOME/elastic-sqli-demo/access.log)
#
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

: "${ELASTIC_API_KEY:?Set ELASTIC_API_KEY}"
: "${ES_URL:?Set ES_URL (Elasticsearch endpoint)}"
KIBANA_URL="${KIBANA_URL:-$(printf '%s' "$ES_URL" | sed 's/\.es\./.kb./')}"
ACCESS_LOG_PATH="${ACCESS_LOG_PATH:-$HOME/elastic-sqli-demo/access.log}"
ES_URL="${ES_URL%/}"; KIBANA_URL="${KIBANA_URL%/}"

KB_H=(-H "Authorization: ApiKey ${ELASTIC_API_KEY}" -H "kbn-xsrf: true" -H "elastic-api-version: 2023-10-31" -H "Content-Type: application/json")
ES_H=(-H "Authorization: ApiKey ${ELASTIC_API_KEY}" -H "Content-Type: application/json")

echo "==> Kibana: ${KIBANA_URL}"
echo "==> ES:     ${ES_URL}"

echo "==> 1/4 Ingest pipeline (logs@custom enrichment -> sqli.raw keyword)"
curl -fsS -X PUT "${ES_URL}/_ingest/pipeline/logs@custom" "${ES_H[@]}" \
  --data-binary "@${HERE}/ingest-pipeline-logs-custom.json" >/dev/null
echo "    ok"

echo "==> 2/4 Detection rule (ES|QL, High)"
# create; if it already exists (409) fall back to update by rule_id
code=$(curl -s -o /tmp/sqli_rule_resp.json -w '%{http_code}' -X POST "${KIBANA_URL}/api/detection_engine/rules" \
  "${KB_H[@]}" --data-binary "@${HERE}/detection-rule.json")
if [ "$code" = "409" ]; then
  echo "    exists -> updating"
  curl -fsS -X PUT "${KIBANA_URL}/api/detection_engine/rules" "${KB_H[@]}" \
    --data-binary "@${HERE}/detection-rule.json" >/dev/null
elif [ "$code" -ge 300 ]; then
  echo "    ERROR ($code):"; cat /tmp/sqli_rule_resp.json; exit 1
fi
echo "    ok"

echo "==> 3/4 Install Custom Logs package (log)"
curl -fsS -X POST "${KIBANA_URL}/api/fleet/epm/packages/log/2.4.4" "${KB_H[@]}" \
  -d '{"force":true}' >/dev/null || true
echo "    ok"

if [ -n "${AGENT_POLICY_ID:-}" ]; then
  echo "==> 4/4 Fleet Custom Logs integration on policy ${AGENT_POLICY_ID}"
  tmp=$(mktemp)
  sed -e "s|__AGENT_POLICY_ID__|${AGENT_POLICY_ID}|" \
      -e "s|__ACCESS_LOG_PATH__|${ACCESS_LOG_PATH}|" \
      "${HERE}/fleet-custom-logs-integration.json" > "$tmp"
  # the _comment key is harmless to Fleet but strip it to be safe
  python3 -c "import json,sys;d=json.load(open('$tmp'));d.pop('_comment',None);json.dump(d,open('$tmp','w'))"
  code=$(curl -s -o /tmp/sqli_pp_resp.json -w '%{http_code}' \
    -X POST "${KIBANA_URL}/api/fleet/package_policies?format=simplified" \
    "${KB_H[@]}" --data-binary "@$tmp")
  rm -f "$tmp"
  if [ "$code" = "409" ]; then echo "    integration already exists";
  elif [ "$code" -ge 300 ]; then echo "    ERROR ($code):"; cat /tmp/sqli_pp_resp.json; exit 1; fi
  echo "    ok — Agent will tail ${ACCESS_LOG_PATH}"
else
  echo "==> 4/4 Skipped Fleet integration (set AGENT_POLICY_ID to enable native shipping)"
  echo "    Without an Agent, use the fallback shipper in ../ship_accesslog.py"
fi

echo "==> Done. Generate an attack, then check Security -> Alerts (tag: SQL Injection)."
