#!/usr/bin/env bash
#
# Remove all Elastic-side configuration created by deploy.sh.
#
# Required env vars: ELASTIC_API_KEY, ES_URL   (KIBANA_URL optional, derived from ES_URL)
#
set -euo pipefail
: "${ELASTIC_API_KEY:?Set ELASTIC_API_KEY}"
: "${ES_URL:?Set ES_URL}"
KIBANA_URL="${KIBANA_URL:-$(printf '%s' "$ES_URL" | sed 's/\.es\./.kb./')}"
ES_URL="${ES_URL%/}"; KIBANA_URL="${KIBANA_URL%/}"
KB_H=(-H "Authorization: ApiKey ${ELASTIC_API_KEY}" -H "kbn-xsrf: true" -H "elastic-api-version: 2023-10-31" -H "Content-Type: application/json")
ES_H=(-H "Authorization: ApiKey ${ELASTIC_API_KEY}")

echo "==> Deleting detection rule"
curl -s -X DELETE "${KIBANA_URL}/api/detection_engine/rules?rule_id=sqli-demo-login-attempt" "${KB_H[@]}" >/dev/null || true

echo "==> Deleting Fleet Custom Logs integration (by name)"
PID=$(curl -s "${KIBANA_URL}/api/fleet/package_policies?perPage=200" "${KB_H[@]}" \
  | python3 -c 'import sys,json;[print(p["id"]) for p in json.load(sys.stdin).get("items",[]) if p.get("name")=="sqli-demo-access-log"]' || true)
if [ -n "${PID:-}" ]; then
  curl -s -X POST "${KIBANA_URL}/api/fleet/package_policies/delete" "${KB_H[@]}" -d "{\"packagePolicyIds\":[\"${PID}\"]}" >/dev/null || true
  echo "    removed ${PID}"
fi

echo "==> Removing logs@custom enrichment (resets to empty pipeline)"
curl -s -X PUT "${ES_URL}/_ingest/pipeline/logs@custom" "${ES_H[@]}" -H "Content-Type: application/json" \
  -d '{"description":"emptied by sqli-demo teardown","processors":[]}' >/dev/null || true

echo "==> Deleting demo data stream"
curl -s -X DELETE "${ES_URL}/_data_stream/logs-sqli_demo.access-default" "${ES_H[@]}" >/dev/null || true

echo "==> Done. (Generated alerts are retained; delete them in Security if desired.)"
