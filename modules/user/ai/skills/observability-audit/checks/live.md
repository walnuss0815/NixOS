# Check: live phase (opt-in)

Run only if the owner enabled the live phase in `SKILL.md` step 1 and named the kubeconfig (and context). You, the main agent, follow this file in `SKILL.md` step 4 and, if the owner said yes, step 6. It is not dispatched to a subagent. Pass the kubeconfig only by flag; never open or print it.

**Allowed:** `query.sh probe` and `query.sh collect` with the request lines below, `query.sh test-alert` (step 6 only), `tool.sh jq|amtool|yq`, and these Kubernetes MCP tools: `resources_list`, `resources_get`, `pods_list`, `pods_list_in_namespace`, `pods_get`, `pods_top`, `nodes_top`, `nodes_stats_summary`, `events_list`, `namespaces_list`. **Everything else is forbidden**: Loki `query`/`query_range`/`tail`, `pods_log`/`nodes_log`, kubectl outside `query.sh`, any Secret or ConfigMap read, any other request, and any retry of a request that timed out or failed (it was heavy: put the item under "Not checked").

A denied path (EACCES/EPERM, 401/403, a permission denial) puts the item under **Not checked** with the reason; no retry with other credentials, no workaround. Every live finding quotes the request line and a short redacted excerpt of the response inline, never only a `<work>` path or an `index.tsv` row (`<work>` is deleted after the run).

## Placeholders

Request lines are TSV: columns separated by one TAB, `#` lines are skipped. Write each request file with the write tool, with `<...>` replaced and real TABs. Absolute timestamps only (never `1y`, `now-7d`):

| Placeholder | Value |
|---|---|
| `<now>` | `date -u +%s` |
| `<d1>`, `<d7>` | `<now>` minus 86400, minus 604800 (`$((<now> - 604800))`) |
| `<obs-ns>` | regex of the observability namespaces from the stack summary, names joined with a pipe (`monitoring`, `mimir`, `loki`, `alloy`) |
| `<ns-label>`, `<app-label>` | Loki label names for namespace and app, from the collector pipeline in the repo (e.g. `namespace`, `app`); unknown: run only the `labels` line first |
| `<tenant>` | backend tenant ID from the stack summary; passed as `--tenant`, never in a line |

## 1. Exposure

For every endpoint of Prometheus, Alertmanager, Pushgateway, VictoriaMetrics, Mimir/Loki/Tempo gateways, Grafana and Alloy/collector UIs: take hostnames from the rendered Ingress/HTTPRoute manifests and the stack summary, probe once with `bash <skill-dir>/scripts/query.sh probe <url>`, and append `component<TAB>url<TAB>http_status<TAB>meaning` to `<work>/live/exposure.tsv`. Use only hostnames and the paths below, never URLs with credentials.

| Component | Probe path | Open when |
|---|---|---|
| Prometheus, VictoriaMetrics, Mimir (`/prometheus` prefix) | `/api/v1/status/buildinfo` | 2xx |
| Alertmanager (Mimir: `/alertmanager` prefix) | `/api/v2/status` | 2xx |
| Loki | `/loki/api/v1/status/buildinfo` | 2xx |
| Pushgateway, Tempo, Mimir distributor | `/metrics` | 2xx (info only: shows no write access) |
| Grafana | `/api/search` | 2xx = anonymous access |
| Alloy / collector UI | `/` or `/-/ready` | 2xx |

`meaning`: `open` (2xx with data), `login` (3xx, 401, 403: a login or tenant header is required), `unreachable` (`000`), `inconclusive` (404, 5xx: wrong path or prefix). `open`: use that URL as a direct target and record a finding (owner: this repo or upstream; for `auth.md`). Everything else: use a port-forward target.

After the guard in section 4 passes, add the Ingresses, HTTPRoutes and `LoadBalancer` Services the MCP lists show (hostnames and IPs only) and probe those the same way.

## 2. Targets

Build `--target` specs from the stack summary (`query.sh --help` has the grammar); one session may use several targets. Names used below: `m` metrics, `a` Alertmanager, `l` Loki, `t` Tempo.

| Stack | Target |
|---|---|
| Prometheus | `m=prom,<ns>/<svc>:9090` |
| VictoriaMetrics | `m=vm,<ns>/<svc>:<port>` (cluster: add `/select/0/prometheus`) |
| Mimir behind a gateway | `m=mimir,<ns>/<svc>:<port>/prometheus` and `a=am,<ns>/<svc>:<port>/alertmanager` (`query.sh` refuses `mimir` without a prefix: at the root, `/api/v1/alerts` is Mimir's Alertmanager config API) |
| Standalone Alertmanager | `a=am,<ns>/<svc>:9093` |
| Loki | `l=loki,<ns>/<svc>:<port>` |
| Tempo | `t=tempo,<ns>/<svc>:<port>` |
| `open` endpoint | the same name with `<kind>,https://host[/prefix]` |

Multi-tenant backends: one `--tenant <tenant>` per session; if metrics, Alertmanager, logs or traces use different tenants, split the session. Run every `collect` in the foreground with the shell tool's timeout `0`:

`bash <skill-dir>/scripts/query.sh collect --out <work>/live/<batch> --kubeconfig <kubeconfig> [--context <ctx>] [--tenant <tenant>] --target <spec>... <work>/live/<batch>.tsv`

Exit 3 means a line was refused and nothing was sent: fix the line. Exit 1: the batch is "Not checked" (tool missing or port-forward failed). After each batch read `index.tsv`: HTTP 401/403 → "Not checked"; 400/404 on a line for another backend or an optional feature (marked below) is expected and means "not available"; `timeout`, `too_large`, `error` → "Not checked", no retry. Condense bodies with `bash <skill-dir>/scripts/tool.sh jq`.

## 3. Metrics batch: `<work>/live/metrics/`

Targets: `m`. Common lines (every backend):

```tsv
# build info of every component, and the node names for the guard
m	/api/v1/status/buildinfo
m	/api/v1/query	query=max by (job, version) ({__name__=~".+_build_info"})
m	/api/v1/query	query=group by (node) (kube_node_info)
# all stored metric names (names only, last day)
m	/api/v1/label/__name__/values	start=<d1>	end=<now>
# targets, samples after relabeling, churn
m	/api/v1/query	query=sum by (job) (up)
m	/api/v1/query	query=count by (job) (up)
m	/api/v1/query	query=up == 0
m	/api/v1/query	query=sum by (job) (scrape_samples_post_metric_relabeling)
m	/api/v1/query	query=sum by (job) (sum_over_time(scrape_series_added[1d]))
# rule groups with health and last error, firing and pending alerts
m	/api/v1/rules
m	/api/v1/alerts
m	/api/v1/query	query=sum by (rule_group) (increase(prometheus_rule_evaluation_failures_total[1d]))
m	/api/v1/query	query=sum by (user, rule_group) (increase(cortex_prometheus_rule_evaluation_failures_total[1d]))
# remote write and collector pipeline
m	/api/v1/query	query=sum by (job) (rate(prometheus_remote_storage_samples_failed_total[1h]))
m	/api/v1/query	query=sum by (job) (rate(prometheus_remote_storage_samples_dropped_total[1h]))
m	/api/v1/query	query=sum by (job) (increase(otelcol_exporter_send_failed_metric_points_total[7d]))
m	/api/v1/query	query=sum by (job) (increase(prometheus_target_scrapes_exceeded_sample_limit_total[1d]))
m	/api/v1/query	query=sum by (job) (increase(prometheus_target_scrapes_sample_out_of_order_total[1d]))
# PVC use and 7-day growth
m	/api/v1/query	query=max by (namespace, persistentvolumeclaim) (kubelet_volume_stats_used_bytes)
m	/api/v1/query	query=max by (namespace, persistentvolumeclaim) (kubelet_volume_stats_capacity_bytes)
m	/api/v1/query	query=max by (namespace, persistentvolumeclaim) (deriv(kubelet_volume_stats_used_bytes[7d]))
# observability pods: working set max vs requests and limits, restarts, OOM, throttling
m	/api/v1/query	query=max by (namespace, pod, container) (max_over_time(container_memory_working_set_bytes{namespace=~"<obs-ns>", container!=""}[7d]))
m	/api/v1/query	query=sum by (namespace, pod) (rate(container_cpu_usage_seconds_total{namespace=~"<obs-ns>", container!=""}[5m]))
m	/api/v1/query	query=max by (namespace, pod, container, resource) (kube_pod_container_resource_requests{namespace=~"<obs-ns>"})
m	/api/v1/query	query=max by (namespace, pod, container, resource) (kube_pod_container_resource_limits{namespace=~"<obs-ns>"})
m	/api/v1/query	query=max by (namespace, pod, container) (kube_pod_container_status_restarts_total{namespace=~"<obs-ns>"})
m	/api/v1/query	query=max by (namespace, pod, container, reason) (kube_pod_container_status_last_terminated_reason{namespace=~"<obs-ns>"} == 1)
m	/api/v1/query	query=sum by (namespace, pod, container) (increase(container_oom_events_total{namespace=~"<obs-ns>"}[7d]))
m	/api/v1/query	query=count by (namespace) (kube_pod_container_status_last_terminated_reason{reason="OOMKilled"} == 1)
m	/api/v1/query	query=sum by (namespace, pod, container) (increase(container_cpu_cfs_throttled_periods_total{namespace=~"<obs-ns>"}[1d])) / sum by (namespace, pod, container) (increase(container_cpu_cfs_periods_total{namespace=~"<obs-ns>"}[1d]))
# node allocatable vs requests of running and pending pods
m	/api/v1/query	query=sum by (node, resource) (kube_node_status_allocatable{resource=~"cpu|memory"})
m	/api/v1/query	query=sum by (node, resource) (kube_pod_container_resource_requests{resource=~"cpu|memory"} * on (namespace, pod) group_left () (kube_pod_status_phase{phase=~"Pending|Running"} == 1))
# SLO inputs: histogram buckets (presence also from the names list) and their boundaries
m	/api/v1/label/le/values	match[]={__name__="apiserver_request_duration_seconds_bucket"}	start=<d1>	end=<now>
m	/api/v1/label/le/values	match[]={__name__="apiserver_request_sli_duration_seconds_bucket"}	start=<d1>	end=<now>
m	/api/v1/label/le/values	match[]={__name__="<gateway-bucket>"}	start=<d1>	end=<now>
# tenancy: series per namespace
m	/api/v1/query	query=sum by (namespace) (scrape_samples_post_metric_relabeling)
```

`<gateway-bucket>`: the request-duration bucket metric of the ingress/gateway found in the names list or the repo (e.g. `nginx_ingress_controller_request_duration_seconds_bucket`); none: delete the line.

Add the block of the backend kind (all lines optional: 400/404 = not available):

Prometheus (`prom`):

```tsv prom
m	/api/v1/status/runtimeinfo
m	/api/v1/status/flags
m	/api/v1/status/tsdb	limit=20
m	/api/v1/query	query=prometheus_tsdb_head_series
m	/api/v1/query	query=sum(rate(prometheus_tsdb_head_samples_appended_total[5m]))
```

Mimir (`mimir`), cardinality analysis is off by default (`-querier.cardinality-analysis-enabled`):

```tsv mimir
m	/api/v1/cardinality/label_names	limit=20
m	/api/v1/cardinality/label_values	label_names[]=__name__	limit=50
m	/api/v1/cardinality/label_values	label_names[]=job	limit=50
m	/api/v1/query	query=sum(cortex_ingester_active_series)
m	/api/v1/query	query=sum by (user) (cortex_ingester_active_series)
m	/api/v1/query	query=sum(rate(cortex_distributor_received_samples_total[5m]))
m	/api/v1/query	query=sum by (user) (rate(cortex_distributor_received_samples_total[5m]))
m	/api/v1/query	query=sum by (user, reason) (increase(cortex_discarded_samples_total[7d]))
m	/api/v1/query	query=max by (limit_name) (cortex_limits_defaults)
m	/api/v1/query	query=max by (user, limit_name) (cortex_limits_overrides)
```

VictoriaMetrics (`vm`):

```tsv vm
m	/api/v1/status/tsdb	topN=20
m	/api/v1/status/metric_names_stats	limit=1000	le=0
m	/api/v1/query	query=vm_cache_entries{type="storage/hour_metric_ids"}
m	/api/v1/query	query=sum(rate(vm_rows_inserted_total[5m]))
m	/api/v1/query	query=sum by (reason) (increase(vm_rows_ignored_total[7d]))
```

Series per metric and label come only from these cardinality/TSDB endpoints (top N), `metric_names_stats` (VictoriaMetrics: names never queried). Without one (Mimir default, Thanos), jobs are ranked by the `scrape_samples_post_metric_relabeling` line, and the names per job come from a second session, `<work>/live/metrics-names.tsv` into `<work>/live/metrics/names/`, one line per job of that result (at most 250, largest first; the rest "Not checked"):

```tsv
m	/api/v1/label/__name__/values	match[]={job="<job>"}	start=<d1>	end=<now>
```

Never `count by (__name__)` over all series, never one query per metric.

## 4. Same-cluster guard, then MCP objects

MCP uses its own kubeconfig, not the named one. Compare before using any MCP result:

1. Metrics side: node names from the `group by (node) (kube_node_info)` row of `metrics/` (restrict to the cluster's `cluster` label from the stack summary if the backend holds several clusters).
2. MCP side: `nodes_top`, keeping only the node names in memory.
3. Equal sets: write `<work>/live/guard.txt` with `result: pass`, both name lists. Different, or either side unavailable (no kube-state-metrics, MCP cannot reach a cluster): `result: fail` or `unavailable` with the reason; discard all MCP results, write none of them to disk, and put every MCP item below under "Not checked" with that reason.

On `pass`, write the results below to `<work>/live/mcp/<tool>-<kind>.txt`. Keep only names, namespaces, labels, selectors, hostnames, restart counts, last termination reason, resource requests/limits; drop env, args, annotations, volumes and everything else. A kind that is not installed ("not found") is "no such CRD", not an error. Never Secrets or ConfigMaps.

| File | Call |
|---|---|
| `resources_list-servicemonitors.txt`, `-podmonitors.txt`, `-probes.txt`, `-prometheusrules.txt`, `-alertmanagerconfigs.txt` | `resources_list` (`monitoring.coreos.com/v1`), all namespaces |
| `resources_list-ingresses.txt`, `-httproutes.txt`, `-services.txt` | `resources_list` (`networking.k8s.io/v1`, `gateway.networking.k8s.io/v1`, `v1` Service: keep `type: LoadBalancer`) |
| `nodes_top-nodes.txt` | `nodes_top` |
| `pods_top-pods.txt` | `pods_top` in the observability namespaces |
| `pods_list_in_namespace-pods.txt` | `pods_list_in_namespace` per observability namespace; `pods_get` only for pods with restarts, for `restartCount` and `lastState.terminated` |
| `events_list-warnings.txt` | `events_list`, Warning events of the observability namespaces (optional) |

Live monitors and rules against the repo show which are present or missing (expressions and route matchers are not kept); against kube-state-metrics they give "selects nothing".

## 5. Alertmanager batch: `<work>/live/alertmanager/`

Targets: `a`, `m`.

```tsv
a	/api/v2/status
a	/api/v2/receivers
a	/api/v2/silences
a	/api/v2/alerts
m	/api/v1/query	query=sum by (integration) (alertmanager_notifications_total)
m	/api/v1/query	query=sum by (integration) (alertmanager_notifications_failed_total)
m	/api/v1/query	query=sum by (integration) (increase(alertmanager_notifications_failed_total[7d]))
m	/api/v1/query	query=sum by (integration, user) (cortex_alertmanager_notifications_total)
m	/api/v1/query	query=sum by (integration, user) (cortex_alertmanager_notifications_failed_total)
m	/api/v1/query	query=max by (job, namespace) (alertmanager_cluster_members)
m	/api/v1/query	query=sum by (state) (alertmanager_alerts)
m	/api/v1/query	query=sum by (state) (alertmanager_silences)
m	/api/v1/query	query=min(alertmanager_config_last_reload_successful)
```

`/api/v2/status` is reduced to cluster, version and uptime; the config comes from the repo. Silences: report `endsAt`; active silences ending in more than 30 days, or matching `alertname` broadly, are findings for `alerts.md`. Mimir keeps the `cortex_alertmanager_*` counters per `user` (tenant).

## 6. Logs batch: `<work>/live/logs/`

Targets: `l`, `m`. Never a log line: only label names, volumes, stream counts and stats.

```tsv
l	/loki/api/v1/labels	start=<d7>	end=<now>
l	/loki/api/v1/label/<ns-label>/values	start=<d7>	end=<now>
l	/loki/api/v1/label/<app-label>/values	start=<d7>	end=<now>
l	/loki/api/v1/index/stats	query={<ns-label>=~".+"}	start=<d7>	end=<now>
l	/loki/api/v1/index/volume	query={<ns-label>=~".+"}	start=<d7>	end=<now>	limit=100	aggregateBy=labels	targetLabels=<ns-label>
l	/loki/api/v1/index/volume	query={<ns-label>=~".+"}	start=<d7>	end=<now>	limit=100	aggregateBy=series	targetLabels=<ns-label>,<app-label>
l	/loki/api/v1/index/volume_range	query={<ns-label>=~".+"}	start=<d7>	end=<now>	step=86400	limit=20	aggregateBy=labels	targetLabels=<ns-label>
l	/loki/api/v1/rules
m	/api/v1/query	query=sum by (tenant) (increase(loki_distributor_bytes_received_total[7d]))
m	/api/v1/query	query=sum by (tenant) (loki_ingester_memory_streams)
m	/api/v1/query	query=sum by (reason, tenant) (increase(loki_discarded_samples_total[7d]))
m	/api/v1/query	query=sum by (job) (increase(loki_write_dropped_entries_total[7d]))
m	/api/v1/query	query=sum by (job) (increase(loki_write_dropped_bytes_total[7d]))
m	/api/v1/query	query=sum by (job) (increase(otelcol_exporter_send_failed_log_records_total[7d]))
m	/api/v1/query	query=max by (limit_name) (loki_overrides_defaults)
```

Label cardinality: from the `labels` row, one second session `<work>/live/logs-values.tsv` into `<work>/live/logs/values/` with one line per label (at most 30):

```tsv
l	/loki/api/v1/label/<label>/values	start=<d7>	end=<now>
```

Report counts; values of labels that can carry personal data (user, ip, path, request or trace id) only redacted. Loki's `index/volume` needs `volume_enabled: true`; a 400/404 is "Not checked: volume API off".

## 7. Traces batch: `<work>/live/traces/`

Only if the stack has Tempo. Targets: `t`, `m`.

```tsv
t	/api/status/buildinfo
t	/api/v2/search/tags
m	/api/v1/query	query=sum(rate(tempo_distributor_spans_received_total[1h]))
m	/api/v1/query	query=sum by (reason) (increase(tempo_discarded_spans_total[7d]))
```

## 8. Test alert (`SKILL.md` step 6)

Only if the owner said yes in step 1. At most one alert per run, never retried.

1. Labels: `alertname=ObservabilityAuditTest`, `severity=<value of the most important paging route>`, plus every label that route matches on (e.g. `team`), from `<work>/alertmanager/`.
2. Receiver: `bash <skill-dir>/scripts/tool.sh amtool`, then `amtool config routes test --config.file=<assembled config> alertname=ObservabilityAuditTest severity=<..> ...` (it prints receiver names). amtool unavailable or config not loadable: the receiver is unknown; say so in step 3. Also read only the `group_wait` of the matched route chain from the same file with `tool.sh yq` (the route's own value, else the nearest parent's, else the default 30s); unreadable: `group_wait` unknown.
3. Ask with the question tool: the labels, the receiver (a real notification, e.g. a mail, reaches people), the 5-minute expiry. Send only on yes; otherwise the evidence-only default stands (counters and route test) and the report says "not sent".
4. Counters before: `collect` into `<work>/live/test-alert/before/`, targets `a`, `m`, request file = the `a /api/v2/alerts` line and the four lines `alertmanager_notifications_total`, `alertmanager_notifications_failed_total`, `cortex_alertmanager_notifications_total` and `cortex_alertmanager_notifications_failed_total` of step 5 (not the 7-day `increase` line). The total counts failed attempts too: delivered = total minus failed.
5. Send: `bash <skill-dir>/scripts/query.sh test-alert --out <work>/live/test-alert/send --kubeconfig <kubeconfig> [--context <ctx>] [--tenant <tenant>] --target a=am,<ns>/<svc>:<port>[/alertmanager] --label alertname=ObservabilityAuditTest --label severity=<..> [--label <k>=<v> ...]`. The HTTP code is the result.
6. Wait until `group_wait` plus two scrape intervals have passed since the send (`sleep` in steps of at most 100 s, in the foreground). Ask with the question tool whether the notification arrived, then repeat step 4 into `<work>/live/test-alert/after/`.
7. Write `<work>/live/test-alert.txt`: labels, receiver, time and HTTP code of the send, `group_wait` and the time waited, the owner's answer (arrived / not arrived / not confirmed), sent and failed counters per integration before and after. Failed up, or sent up without arrival, is a finding for `alerts.md`; no counter change is a finding only if the full wait was reached. With `group_wait` unknown, or the wait cut short, write "counters inconclusive" and base the result on the owner's answer.

## Files for the checks

| File | Content |
|---|---|
| `<work>/live/exposure.tsv` | `component`, `url`, `http_status`, `meaning` |
| `<work>/live/guard.txt` | `result: pass`, `fail` or `unavailable`, node name lists, reason |
| `<work>/live/{metrics,metrics/names,alertmanager,logs,logs/values,traces}/` | `index.tsv` and `<n>.json` per request |
| `<work>/live/mcp/<tool>-<kind>.txt` | reduced MCP results (only after `pass`) |
| `<work>/live/test-alert.txt`, `<work>/live/test-alert/` | test alert record and counters |
