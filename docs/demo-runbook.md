# Demo runbook

A presenter script for running the SQL injection detection demo live.

## Before the meeting (one-time setup)

1. **Deploy Elastic config** (see [`../elastic/README.md`](../elastic/README.md)):
   ```sh
   cd ../elastic && ./deploy.sh
   ```
   Confirm in Kibana:
   - **Security → Rules**: "SQL Injection Attempt - Demo Login App" is enabled.
   - **Fleet → Agents**: the demo host's Agent is healthy and has the
     "sqli-demo-access-log" integration (if using native shipping).

2. **Start the app** from the repo root:
   ```sh
   php -S 127.0.0.1:8080
   ```

3. **Smoke test** (do this privately, not on stage): submit `admin' --`, confirm
   an alert appears within ~60s, then optionally clear test alerts in Security.

## On stage (5–7 minutes)

1. **Set the scene** (slide deck `presentation.html`, ~2 min).
   Open it in a browser; arrow keys / `F` for fullscreen.

2. **Show the vulnerable code** — `login.php`, the interpolated `$sql` line.
   "User input becomes the query."

3. **Run the attack.** Open `http://127.0.0.1:8080/index.html`:
   - Username: `admin' --`
   - Password: `anything`
   - Submit → "Authenticated as Demo Administrator." No password needed.

4. **Pivot to Elastic.** Security → Alerts, filter tag `SQL Injection`.
   The High alert is there. Open it and walk through:
   - `sqli.raw` — the exact payload.
   - `source.ip` — where it came from.
   - MITRE T1190 mapping and the triage notes.

5. **Show the detection logic.** Security → Rules → open the rule → the ES|QL
   query. Explain the keyword match (precise, no false positives on real logins).

6. **Optional flourishes.**
   - Run `' UNION SELECT 1, username, password FROM users -- ` to show credential
     extraction also detected.
   - Create a Case from the alert to show SOC workflow.

## Talk track: SIEM vs endpoint

If asked "does Elastic Defend block this?": SQLi is application-layer. Defend
(endpoint) sees the app's process/file/network activity but not the malicious SQL
inside the request. Detection here comes from ingesting the app log + this rule —
the SIEM layer. The strength is one platform spanning endpoint, network, and log
analytics.

## Reset between runs

Nothing required — Filebeat/the shipper tails from end-of-file, so each new
submission produces a fresh alert. To clear accumulated alerts, use the Alerts
table in Security. To remove everything, run `../elastic/teardown.sh`.

## Troubleshooting

| Symptom | Check |
|---------|-------|
| No alert after attack | Is data arriving? `GET logs-sqli_demo.access-default/_search`. Is the Agent integration healthy / the shipper running? |
| Alert fires on normal logins | The `logs@custom` enrichment isn't applied — confirm the pipeline exists and `sqli.raw` is populated on new docs. |
| Agent healthy but no docs | Filebeat registry may be at EOF from a prior read. Append a new line (submit again); only new lines ship. |
| `Stream template not found` creating the integration | Use the `?format=simplified` endpoint (deploy.sh already does). |
