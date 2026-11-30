---
name: observability-audit
description: Use when asked to audit or review the observability (monitoring, alerting, logging, SLOs) of a GitOps Kubernetes repository, optionally including its live cluster, or to answer "what would we not notice", "which alerts are missing", "what is scraped but never used" or "does the monitoring fit the cluster", with a written observability audit report.
compatibility: Requires bash, git, curl and network access; kubectl, pint, promtool, amtool, mimirtool, jq, yq, helm, kustomize, jsonnet and vendir come from PATH or Nix.
---

# Observability audit

Audit the observability stack (metrics, logs, traces, collectors, Alertmanager, Grafana) of a GitOps + Kubernetes repository and, only if the user enables it, of the live cluster it deploys. It answers: would we notice a failure, and will the stack keep working. The output is one report file. The audit reads; the only write besides the report is an opt-in test alert. CVEs, image scans and general RBAC belong to `security-audit`; the report points there.

## Never

- Read, print or send secret values. Same file list as `security-audit` (secrets files, tfvars, tfstate, kubeconfig, talosconfig, `.env`, keys, credentials), Kubernetes Secret data, and any config field that holds a password, token or webhook URL. Report where, never the value.
- Read log lines. No Loki `query`, `query_range` or `tail`, no MCP `pods_log`/`nodes_log`, no `kubectl logs`. Only label names, stream counts, volumes and stats.
- Write to the cluster or any API. GET only; the single exception is the confirmed test alert sent by `query.sh`.
- Run kubectl outside `query.sh`; open port-forwards outside `query.sh`.
- Send heavy queries: no per-metric loops, no `mimirtool analyze prometheus` or `analyze grafana` against live systems, no `promtool tsdb analyze`, no exec into pods. Only requests on the `query.sh` allowlist.
- Log in anywhere or use any credential except the named kubeconfig.
- Touch the cluster unless the live phase is enabled.
- Present a proposed SLO target as a violated one.
- Put repo content into web searches.
- Work around a sandbox or permission denial or a 401/403: "Not checked" with the reason.
- Report a finding without evidence: the source `path:line` in the repo for repo findings (a rendered file only as a secondary reference), the request line and a short redacted excerpt of the response, quoted inline, for live findings. Never only a `<work>` path: `<work>` is deleted in step 8.

## Workflow

`<skill-dir>` is the absolute base directory of this skill, `<work>` the work dir from step 1.

1. **Scope.** Confirm the repo root. Ask with the question tool: whether to run the live phase (default: no); if yes, which kubeconfig (and context) — never opened, only passed by flag — and whether to send a test alert (default: no). Create the work dir: `mkdir -p /tmp/opencode/observability-audit && mktemp -d /tmp/opencode/observability-audit/<repo-name>.XXXXXX`.
2. **Stack detection.** Record a stack summary: metrics backend, log backend, traces backend, collectors, where rules are loaded (Prometheus, Mimir/Loki ruler, vmalert, Grafana-managed), Alertmanager location, receivers, dashboard provisioning, GitOps tool, rendering tools, tenancy model (Capsule, HNC, namespace per team, none), backend tenancy (tenant IDs, `X-Scope-OrgID`), retention and storage, node sizes (IaC, docs). Record ownership: vendored upstreams and repos that Argo CD/Flux deploy from outside this repo. Read README, docs and runbooks; every statement about monitoring ("no dead man's switch", "mails every 4 hours") goes into an **assumptions list** for the checks to verify.
3. **Inventory and extraction.** List components with version and `path:line` of the pin. Render manifests into `<work>/rendered/` (`helm`, `kustomize`, `jsonnet`, `vendir` via `tool.sh`; a missing tool or unfetchable source goes under "Not checked"; never with credentials; `git status --porcelain` must be unchanged afterwards). Argo CD Jsonnet apps: pass the TLAs from `spec.source.directory.jsonnet.tlas` (`--tla-str`/`--tla-code`). `helm dependency build` only from public repos. Set `HELM_CACHE_HOME`, `HELM_CONFIG_HOME` and `HELM_DATA_HOME` to directories under `<work>/helm` (the sandbox denies `~/.config/helm`). Note each render's command, TLAs and chart dependencies for the report's Method line. Extract into `<work>/`:
   - `rules/`: every alerting and recording rule as plain Prometheus rule files (PrometheusRule `.spec`, ruler ConfigMaps, chart rules);
   - `dashboards/`: dashboard JSON (ConfigMaps, GrafanaDashboard CRs, files);
   - `alertmanager/`: the Alertmanager config, assembled where it is generated (e.g. Alloy `mimir.alerts.kubernetes` + AlertmanagerConfig CRs) as far as the repo allows;
   - `metrics-used.txt`: metric names used by rules, dashboards (`mimirtool analyze rule-file` / `analyze dashboard`), SLO specs, HPA/KEDA/prometheus-adapter configs and collector pipelines.
4. **Live collection** (only if enabled; you, the main agent, following `checks/live.md`): exposure check, then one `query.sh` session collecting the fixed live data set into `<work>/live/`, plus MCP object lookups. It is collected once, before the checks, so subagents need no cluster access and the query load on the stack stays controlled.
5. **Checks.** Choose the check files:

   | Check file | Run when |
   |---|---|
   | `checks/blind-spots.md` | always |
   | `checks/alerts.md` | always |
   | `checks/slo.md` | always |
   | `checks/usage.md` | always |
   | `checks/auth.md` | always |
   | `checks/capacity.md` | always |
   | `checks/tenancy.md` | stack detection found tenancy |

   Dispatch one subagent per chosen row, all in one batch. Give each: the repo root, `<work>` and `<skill-dir>` as absolute paths, the stack summary, the assumptions list, the inventory, the absolute path of its check file and of `report-template.md`, and the **Never** list above verbatim. Each subagent writes everything it found to `<work>/results/<check>.md` (`<check>` = the check file's name without `.md`; create `<work>/results/` if missing): findings in the template's finding format, its "Not checked" items, and the table rows it owns (the template says which). Its reply is at most about 15 lines and holds only: the path of that file, the count of findings per severity and of "Not checked" items, and its top 3 findings, one line each (title, severity, evidence). The findings themselves are never repeated in the reply. Without a subagent tool, work through the same check files yourself, one after another, writing the same files.
6. **Test alert** (only if the live phase is enabled and the owner said yes): follow `checks/live.md` yourself: show labels and receiver, get a yes, send once.
7. **Report.** Read the files in `<work>/results/` and your live findings, and merge them. One finding per root cause (merge duplicates, keep all evidence), severity by the scale below, owner and practice on every finding, all tables complete. Evidence must stand after step 8 deletes `<work>`: a `rendered/`, `rules/` or `alertmanager/` citation gets its source `path:line`, an `index.tsv` row its request line and a redacted excerpt inline. A dispatched check without its results file goes under "Not checked" (`<check>`: no result) and every row it owns says `not checked` — never "covered". Write it following `report-template.md` to `docs/observability/YYYY-MM-DD-observability-audit.md` in the audited repo, first free suffix (none, `-2`, `-3`, ...), never overwriting: write with `set -C` so the shell refuses to overwrite, e.g. `(set -C; cat <work>/report.md > <file>)`. Do not commit.
8. **Clean up.** Check that no port-forward from this run is left (`pgrep -af 'kubectl.*port-forward'`; stop only the ones this run started), then delete `<work>`: `rm -r <work>` (if denied: `find <work> -delete`). Reply with the report path and the top 5 findings.

## Scripts

Call them as `bash <skill-dir>/scripts/<name>`, in the audited repo, in the foreground; `--help` shows the interface.

| Script | Purpose | Output |
|---|---|---|
| `tool.sh <name>` | Path of `kubectl`, `pint`, `promtool`, `amtool`, `mimirtool`, `jq`, `yq`, `helm`, `kustomize`, `jsonnet`, `vendir` from PATH or Nix. Version flags: `pint version`, `mimirtool version` | path on stdout; exit 1 = not available (reason on stderr), list it under "Not checked"; exit 2 = unknown name |
| `query.sh probe <url>` | One unauthenticated GET to a component's status path, no redirects | `<http_code>\t<url>` (`000` = unreachable); 2xx with data = open |
| `query.sh collect --out <dir> [--kubeconfig <path>] [--context <ctx>] [--tenant <id>] --target <spec>... <requests.tsv>` | GET-only requests from a built-in allowlist, through a `kubectl port-forward` it starts and stops itself, or directly to a URL | `<dir>/index.tsv` (n, target, path, params, http_status, bytes, seconds) and bodies `<dir>/<n>.json`; `http_status` is the HTTP code or `timeout`, `too_large`, `error` |
| `query.sh test-alert --out <dir> [--kubeconfig <path>] [--context <ctx>] [--tenant <id>] --target <spec> --label <k>=<v>...` | The only POST: one alert (expires after 5 minutes) to an Alertmanager target; `alertname` label required | HTTP code on stdout; one row in `<dir>/index.tsv` |
| `query.sh --self-test` | Allowlist check without network | exit 0 = pass |

`query.sh` exit codes: 0 done (HTTP errors are rows, not failures), 1 tool missing or port-forward failed ("Not checked"), 2 bad usage, 3 a request was refused (nothing was sent). Target spec, kinds and request file format: `query.sh --help`. A target is `<name>=<kind>,<namespace>/<service>:<port>[/<prefix>]` (port-forward, needs `--kubeconfig`) or `<name>=<kind>,<http(s)://host[:port][/prefix]>` (direct). Set the shell tool's timeout to `0` for `collect`: it waits for the port-forward and runs up to 300 requests.

## Severity

"Untrusted party" means the least trusted party that can reach the component: the internet, a tenant, or anyone on the private network, as in `security-audit`. State which one in each finding's Impact where it matters.

| Severity | Meaning |
|---|---|
| Critical | No alert can reach anyone; a failure that takes customers down raises no alert; an untrusted party can read or write observability data |
| High | A whole failure class has no alert; a resource runs out within 14 days |
| Medium | An alert exists but is late, noisy or misrouted; a resource runs out within 90 days; a tenant can exhaust a shared limit |
| Low | Hygiene; unused data that costs resources |
| Info | Notes |

## Common mistakes

- Querying metric by metric: one `collect` session with a request list, never loops; a heavy query can OOM the small querier that also evaluates the alerts.
- Reading log lines, even "just a sample": only label names, stream counts and volumes.
- Running kubectl outside `query.sh`, or opening a port-forward by hand.
- Trusting a README or comment ("no dead man's switch", "mails every 4 hours") over the config it describes.
- Citing a file without a line.
- Writing "covered" or "yes" for a row or component that was not checked: the cell says `not checked (<why>)`.
- Using MCP object results without the same-cluster guard in `checks/live.md`.
- Treating "Can fire" as proof an alert works: it is a metric-name check, label mismatches are not detected.
- Presenting a proposed SLO target as violated.
- Leaving `<work>` or a port-forward behind.
- Calling `query.sh collect` with the shell tool's default 2-minute timeout: the call is cancelled mid-session and the port-forward may linger. Use `0`.
- Assuming the owner owns every repo: set the Owner field (vendored upstream, app repo, cluster owner).
