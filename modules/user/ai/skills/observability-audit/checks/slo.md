# Check: SLOs

Practice: SRE workbook, Alerting on SLOs (https://sre.google/workbook/alerting-on-slos/), the four golden signals (https://sre.google/sre-book/monitoring-distributed-systems/).

Questions: do SLOs exist, are they implemented correctly, and is the data to build them there? You read `<work>` only: never the cluster, never a log line, never a secret value. Write `<work>/results/slo.md` with `## Findings`, `## SLOs` (the table below: one row per SLO found, then one row per SLI candidate without an SLO), and `## Not checked`. Findings use the finding format of `report-template.md` with temporary IDs `slo-<n>`; the merge assigns the final ones.

Two rules before anything else:

- **A target is never reported as violated.** This check judges whether SLOs exist, are implemented correctly and can be built from the data. It computes no attainment, no error budget left, no "the SLO is missed". A target suggested by this check is marked `proposal`, is a placeholder for the owner to choose, and is never a finding by itself. A target found in the repo is not evaluated against data either.
- **A missing SLO is not a missing alert.** Failure classes without an alert are `blind-spots` and `alerts` findings (High or Critical there). Here the finding is the missing SLI data or the wrong implementation, and its severity stays at Medium or below.

## Inputs

- `<work>/rules/` (recording and alerting rules), `<work>/rendered/` and the repo (SLO specs), `<work>/dashboards/`, `<work>/metrics-used.txt`, `<work>/alertmanager/`, the stack summary (retention, tenancy model, outside view), the assumptions list (verify every SLO or SLA statement against the config it describes), the repo's docs.
- Live data only if the live phase ran (`<work>/live/`, files and queries in `checks/live.md`, "Files for the checks"): `metrics/` has `index.tsv` (match the row by path and params, then read `<n>.json` with `bash <skill-dir>/scripts/tool.sh jq`) with the stored metric names (`/api/v1/label/__name__/values`, last day), the `le` values of `apiserver_request_duration_seconds_bucket`, `apiserver_request_sli_duration_seconds_bucket` and the gateway bucket metric, and the rule groups with health (`/api/v1/rules`). A missing live file makes the cell that needs it `not checked (<why>)`, never `no`. Repo-only runs: `not checked (live phase off)` for presence of data.
- Tools: `bash <skill-dir>/scripts/tool.sh yq|jq|promtool|amtool` print a path (exit 1 = not available: that item goes under "Not checked").

## 1. Find the SLOs

Search the repo (not only `rendered/`; spec files may be outside the rendered paths), `rules/`, `dashboards/` and the docs. Every hit gets `path:line`.

| What | Pattern |
|---|---|
| Sloth, Kubernetes | `kind: PrometheusServiceLevel` (`apiVersion: sloth.slok.dev/v1`); fields `spec.service`, `spec.slos[].objective`, `sli.events.errorQuery`/`totalQuery`, `alerting.pageAlert`/`ticketAlert` |
| Sloth, files | `version: "prometheus/v1"` with `slos:`; its output has recording rules `slo:sli_error:ratio_rate<window>`, `slo:objective:ratio`, `slo:error_budget:ratio`, `slo:time_period:days`, `slo:current_burn_rate:ratio`, `slo:period_burn_rate:ratio` and labels `sloth_id`, `sloth_service`, `sloth_slo` |
| Pyrra | `kind: ServiceLevelObjective` (`apiVersion: pyrra.dev/v1alpha1`); fields `spec.target` (a string), `spec.window`, `spec.indicator.ratio`/`latency`; its output has recording rules `<metric>:burnrate<window>`, `<metric>:increase<window>`, and `pyrra_objective`, `pyrra_availability` |
| OpenSLO | `kind: SLO` with `apiVersion: openslo/...` (`spec.objectives`, `spec.timeWindow`, `spec.indicator`) |
| Recording rules | any `record: slo:*` or `record: *:burnrate*` in `rules/`; Kubernetes mixin `apiserver_request:burnrate*` |
| Burn-rate alerts | alert names matching `(?i)(burn|errorbudget|slo)`, expressions comparing two windows against a factor times the budget, labels `short`/`long` (Pyrra), `sloth_slo` |
| Grafana SLOs | Terraform resource `grafana_slo`, metrics `grafana_slo_*` in `metrics-used.txt` or dashboards (Grafana Cloud only: record it, do not audit it) |
| Dashboards | panels or titles with `SLO`, `error budget`, `burn` in `dashboards/` |
| Statements | `grep -rniE 'SLO|SLA|SLI|error budget|uptime|availability target|99\.[0-9]+ ?%'` over README, `docs/`, runbooks: SLA or SLO figures promised to customers, even when nothing implements them |

Each hit becomes a row. An SLA/SLO statement in the docs without an implementation: SLO cell `partial (stated in <path:line>, not implemented)`. Two tools generating the same SLO, or a spec whose output is not loaded (no matching rule file in `rules/`, rule group absent from the live `/api/v1/rules`): note it; an SLO that is specified but whose rules are not loaded is `partial (spec exists, rules not loaded)`.

## 2. Quality of each SLO found

Check every SLO against https://sre.google/workbook/alerting-on-slos/ (chapter 5, approach 6, multiwindow multi-burn-rate). Read the generated or handwritten `expr` (Sloth and Pyrra output in `rules/` or `rendered/`).

- **Multiwindow, multi-burn-rate alerts.** Page: 14.4× burn over 1h with a 5m short window, and 6× over 6h with a 30m short window. Ticket: 1× over 3d with a 6h short window. These factors are the 2%, 5% and 10% of the error budget of a 30-day period (burn = budget fraction × period ÷ window); for another period keep the fractions and rescale. Findings:
  - alert on one window only, or a `for:` duration as the only guard (the workbook does not recommend durations for SLO alerts): Medium;
  - no page-level alert, or no ticket-level alert: Medium (a slow burn goes unseen, or a fast burn only opens a ticket);
  - the long and short window of one alert not both in the `and` condition: Medium;
  - factors or windows that differ from the numbers above without being a tool default: Low, say which and why it matters (detection time, reset time).
  - Tool defaults count as `yes`, with an Info note where they differ: Sloth generates 14.4× over 1h/5m, 6× over 6h/30m (page) and 3× over 1d/2h, 1× over 3d/6h (ticket); Pyrra generates four alerts (for a 28-day window 14× over 1h/5m, 7× over 6h/30m, 2× over 1d/2h, 1× over 4d/6h). Check that the severity labels they produce are routed (below).
- **A page alert that can never fire.** The 14.4× threshold is `14.4 × (1 − target)`; above 1 (a target below about 93.06%) a complete outage cannot reach it, so the page alert never fires. Same test for each factor. Finding: Medium. The workbook's "Extreme availability goals" section covers both ends (very low and very high targets).
- **Routed.** Run `amtool config routes test --config.file=<work>/alertmanager/<file> alertname=<name> severity=<value> [other labels]` (path from `tool.sh amtool`) with each generated alert's labels (Sloth `pageAlert.labels`/`ticketAlert.labels`, Pyrra `severity` `critical`/`warning` plus the `short`/`long` labels). A burn-rate alert that lands on `null` or nothing: Medium (the SLO then alerts nobody; a route that swallows every critical alert is a `blind-spots` finding). Cell vocabulary and delivery evidence as in `checks/blind-spots.md` ("Reaches a person").
- **Measured at the edge.** The SLI should see what the customer sees: ingress/gateway or load balancer metrics, a probe from outside, or the API server's own request metrics for the Kubernetes API. An SLI taken from an application's internal handler metric misses gateway errors, TLS failures and routing problems: Low (Medium if the journey has no edge SLI at all, and the app SLI is the only one). Say which metric the SLI uses and where it is measured.
- **Errors are 5xx, not 4xx.** The SLI error selector should match server errors: `code=~"5.."`, `status=~"5.."`, `grpc_code` of server-side failures. `4..` counted as errors (clients' mistakes burn the budget) is a finding: Medium. `429` and 503 shedding counted as errors is a choice, mention it as Info. Success counted by `code="200"` (everything else an error) is the same finding.
- **Latency threshold on a bucket boundary.** A latency SLI is `bucket{le="<threshold>"}` over `count`; the threshold must be an `le` value that exists. Offline: the instrumentation or chart that defines the buckets. Live: the `le` values in the `label/le/values` responses of `metrics/` (apiserver, gateway). A threshold between two boundaries is silently rounded by `histogram_quantile` or never matches (`le="0.3"` where the boundaries are 0.25 and 0.5): Medium. A latency SLI on a bucket metric that is dropped or absent: see section 3 (SLI data `no`).
- **SLO period within retention.** The period of the SLO (Sloth `slo:time_period:days` or the spec's period, Pyrra `spec.window`, OpenSLO `timeWindow`) must be at most the retention of the backend that holds the SLI and the recording rules (stack summary: Prometheus `--storage.tsdb.retention.time` (default 15d), Mimir `compactor_blocks_retention_period` (0 keeps everything), VictoriaMetrics `-retentionPeriod`, Thanos per-resolution retention; the repo path of the value). A 30-day SLO on 15-day retention cannot be computed: Medium. Retention not in the repo: `not checked (retention not in the repo)`. Evaluating a rule over a 30-day range on a small querier is heavy; mention it only if the stack summary shows a querier or ruler memory limit that looks small (the sizing is `capacity`'s).
- **Low-traffic services.** A journey with few requests makes a single error a page-level burn (workbook, "Low-Traffic Services and Error Budget Alerting"). The live data set has no request-rate query, so traffic is judged from the repo only (a service that is a single job, an internal tool, a tenant route nobody uses): say `not checked (no request rate in the live data)` rather than guess, and name the workbook's options in the Fix (synthetic traffic from a probe, combine services, a lower target or a longer window).
- **Owner of the SLO.** An SLO for a customer's application belongs to the app repo; for the platform (API, ingress, DNS, alert pipeline), to this repo or the cluster owner. Recording rules that come from a vendored chart or mixin: upstream.

## 3. SLI readiness and the table

Header: `User journey | SLI data | SLO | Burn-rate alerts | Period fits retention | Owner`. One row per SLO found (section 2) and one row per candidate below that has no SLO; candidates that exist twice (platform plus per tenant) get one row each. Cells use the vocabulary of `report-template.md`: `yes`, `no`, `partial (<why>)`, `not checked (<why>)`, `n/a (<why>)`.

Candidates by cluster type:

| Cluster type | Candidate journey | SLI data to look for (names are examples; use the stack's) |
|---|---|---|
| Every cluster | Kubernetes API availability | `apiserver_request_total` with `code`: errors `code=~"5.."`, total all (exclude `WATCH` and `CONNECT` verbs) |
| Every cluster | Kubernetes API latency | `apiserver_request_sli_duration_seconds_bucket` (and `_count`), or `apiserver_request_duration_seconds_bucket`; a boundary such as `le="1"` |
| Every cluster | Ingress/gateway availability, per route | the controller's request counter with a status code and a route/host/service label (nginx `nginx_ingress_controller_requests`, Traefik `traefik_service_requests_total`, Envoy/Gateway API implementations: the equivalent) |
| Every cluster | Ingress/gateway latency, per route | the controller's request-duration histogram (`nginx_ingress_controller_request_duration_seconds_bucket`, `traefik_service_request_duration_seconds_bucket`, ...) |
| Every cluster | DNS | `coredns_dns_responses_total` by `rcode` (errors `SERVFAIL`), `coredns_dns_request_duration_seconds_bucket` |
| Every cluster | Alert pipeline freshness | notification success: `alertmanager_notifications_total` and `alertmanager_notifications_failed_total` (Mimir: `cortex_alertmanager_*`), and an end-to-end heartbeat (a Watchdog alert that reaches an external receiver) |
| Multi-tenant | The same per tenant | the same ingress/gateway and API metrics with a tenant label (namespace, host, route, `X-Scope-OrgID` tenant) that survives relabeling |
| Multi-tenant | GitOps sync success | `argocd_app_info` (`sync_status`, `health_status`), Flux controller metrics or `gotk_*` |
| Multi-tenant | Pod start time | `kubelet_pod_start_sli_duration_seconds_bucket` (Kubernetes versions that export it) |
| Outside view | External probe | `probe_success`, `probe_http_status_code`, `probe_duration_seconds` from a Blackbox exporter that runs outside the cluster; Grafana Synthetic Monitoring; an external uptime service |

Columns:

- **SLI data:** `yes` when the metric names are in the stored names list and the labels the SLI needs are there (live), and nothing in the repo drops them; `partial (<why>)` for availability but no latency buckets, one route of many, or the label for the tenant missing; `no (<why>)` when the metric does not exist in the stack or the repo drops it: look in `rendered/` and the collector config for relabel `drop`/`keep` rules that remove the name (for example `metricRelabelings` with `action: drop` on `apiserver_request_duration_seconds_bucket`, Alloy `prometheus.relabel` rules, `keep` regexes of an allow list) and cite `path:line`; `not checked (live phase off)` when the repo shows the signal is scraped and not dropped but no live names list exists. A signal dropped in the repo is `no` even in repo-only runs.
- **SLO:** `yes (<target> over <period>, <path:line>)` for a target in the repo; `partial (stated in <path:line>, not implemented)` for docs only; for a candidate row `proposal: <target> over <period>` (the placeholder used in the Fix sketch, chosen by the owner, never a measured or violated value), or `no` if no data exists to even propose one.
- **Burn-rate alerts:** `yes` (multiwindow multi-burn-rate as in section 2, loaded and routed), `partial (<which is missing>)`, `no`, `not checked (<why>)` (no live rule list); `n/a (no SLO)` is not allowed: a journey without an SLO is `no`.
- **Period fits retention:** `yes (<period> <= <retention>)`, `no (<period> > <retention>)`, `not checked (<why>)`; a candidate row uses the proposal's period.
- **Owner:** per the finding format. Platform journeys on a vendored chart: where the scrape or relabel is changed decides it.

Findings from the table:

- No SLO anywhere in the repo, and SLI data exists for the platform journeys: one finding, Medium (a judgement: not in the severity scale; the failure class itself is covered by the alert checks), Fix = the sketch below for the best-supported journey, with `proposal`.
- SLI data missing for a journey (a dropped histogram, no per-route label, nothing measured at the edge): one finding per root cause (e.g. one finding for "API server latency buckets dropped", not one per SLO), Medium; Low for a candidate in "Multi-tenant" or "Outside view" rows whose absence is already a `blind-spots` or `tenancy` finding (reference its ID in Notes).
- SLO implementation problems from section 2: severities given there.
- A finding for every row whose SLI data or Burn-rate cell is `no` or `partial`, or covered by another row's finding.

## 4. The Fix: SLI query plus a sketch

Every SLI-readiness finding and every candidate row gets a Fix with the SLI as PromQL, then a sketch in the tool the stack already uses (Sloth CRD or Pyrra when the repo or stack summary shows one; otherwise whichever fits the rule loader: Pyrra needs the Prometheus Operator, or its filesystem mode; Sloth `generate` writes plain Prometheus rule files that a Mimir or Loki ruler can load). Targets are `proposal` and left to the owner:

```promql
# availability SLI (errors / total), one route; use the stack's metric and labels
sum(rate(nginx_ingress_controller_requests{status=~"5..", ingress="<ingress>"}[5m]))
/
sum(rate(nginx_ingress_controller_requests{ingress="<ingress>"}[5m]))
# latency SLI (share slower than the threshold; "<threshold>" must be an existing le boundary)
1 - (
  sum(rate(apiserver_request_sli_duration_seconds_bucket{le="<threshold>", verb!~"WATCH|CONNECT"}[5m]))
  /
  sum(rate(apiserver_request_sli_duration_seconds_count{verb!~"WATCH|CONNECT"}[5m]))
)
```

```yaml
# Sloth (Kubernetes CRD), target is a proposal
apiVersion: sloth.slok.dev/v1
kind: PrometheusServiceLevel
metadata:
  name: <service>-slo
  namespace: <monitoring namespace>
spec:
  service: <service>
  slos:
    - name: requests-availability
      objective: 99.9 # proposal, owner decides
      sli:
        events:
          errorQuery: sum(rate(nginx_ingress_controller_requests{status=~"5..", ingress="<ingress>"}[{{.window}}]))
          totalQuery: sum(rate(nginx_ingress_controller_requests{ingress="<ingress>"}[{{.window}}]))
      alerting:
        name: <Service>HighErrorRate
        pageAlert:
          labels: { severity: critical }
        ticketAlert:
          labels: { severity: warning }
```

```yaml
# Pyrra, latency SLO on the API server, target and window are proposals
apiVersion: pyrra.dev/v1alpha1
kind: ServiceLevelObjective
metadata:
  name: apiserver-latency
  namespace: <monitoring namespace>
  labels:
    prometheus: <the label the operator selects rules by>
    role: alert-rules
spec:
  target: "99" # proposal, owner decides
  window: 28d # proposal; must not exceed retention
  indicator:
    latency:
      success:
        metric: apiserver_request_sli_duration_seconds_bucket{le="<threshold>", verb!~"WATCH|CONNECT"}
      total:
        metric: apiserver_request_sli_duration_seconds_count{verb!~"WATCH|CONNECT"}
```

The fix for missing data is a change in the scrape config, not an SLO: remove the `drop` rule or add the metric to the `keep` list, with `path:line`, and the series cost from `checks/usage.md` (a bucket metric costs one series per `le` value and label set). Say in the Fix where the generated rules are loaded (Prometheus Operator `PrometheusRule`, Mimir ruler through the rules sync, the backend's ruler), because a spec nothing loads protects nothing.

## Not checked

List every row or item you could not decide and why (live phase off, tool missing, retention not in the repo, SLOs of customer app repos you cannot read, Grafana Cloud SLOs, traffic volume of a journey, source outside the repo). A cell without evidence is `not checked`, never `yes`.
