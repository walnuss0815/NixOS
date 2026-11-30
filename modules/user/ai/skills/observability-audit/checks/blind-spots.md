# Check: blind spots

Practice: Prometheus alerting practice (https://prometheus.io/docs/practices/alerting/), the four golden signals (https://sre.google/sre-book/monitoring-distributed-systems/), OWASP Kubernetes Top 10 K10 Inadequate Logging And Monitoring (https://owasp.org/www-project-kubernetes-top-ten/2025/en/src/K10-Inadequate-Logging-And-Monitoring.html).

Question: what could fail and no one would see it? You read `<work>` only: never the cluster, never a log line, never a secret value. Write `<work>/results/blind-spots.md` with `## Findings`, `## Failure modes` (the table below, one row per failure mode), `## Coverage rows` (the `OWASP K10` row) and `## Not checked`. Findings use the finding format of `report-template.md` with temporary IDs `blind-spots-<n>`; the merge assigns the final ones.

## Inputs

- `<work>/rules/`, `<work>/alertmanager/`, `<work>/rendered/`, `<work>/metrics-used.txt`, the stack summary, the assumptions list (verify each statement about monitoring against the config it describes).
- Live data only if the live phase ran (`<work>/live/`, see the table in `checks/live.md`): `metrics/` (rule groups, `up`, metric names), `alertmanager/` (receivers, counters, silences), `mcp/` (only if `guard.txt` says `result: pass`), `test-alert.txt`. A missing live file makes the cell that needs it `not checked (<why>)`, never `no`.
- Use the reference alert names in `checks/alerts.md` to recognise equivalent alerts. Match by meaning, not by name.

## Failure-mode table

Header: `Failure | Collected | Alert | Can fire | Reaches a person | Owner`. First column verbatim (the minimum rows), plus the rows marked `+`. Cells use the full vocabulary of `report-template.md` ("Cell vocabulary"), including `no (no alert)` and `n/a (<why>)`.

| Failure | Key signal to look for |
|---|---|
| node down/NotReady | `kube_node_status_condition`, `up` of node-exporter and kubelet |
| node disk/memory/PID pressure | `kube_node_status_condition` (DiskPressure, MemoryPressure, PIDPressure), `node_filesystem_*`, `node_memory_*` |
| clock skew | `node_timex_offset_seconds`, `node_timex_sync_status` |
| kubelet | `up{job=~".*kubelet.*"}`, `kubelet_*` |
| API server down or slow | `up` of apiserver, `apiserver_request_total`, `apiserver_request_duration_seconds_bucket` |
| etcd (leader changes, fsync, DB size) | `etcd_server_leader_changes_seen_total`, `etcd_disk_wal_fsync_duration_seconds_bucket`, `etcd_mvcc_db_total_size_in_bytes` |
| scheduler and controller-manager | `up` of kube-scheduler and kube-controller-manager |
| CoreDNS | `coredns_dns_responses_total`, `coredns_dns_request_duration_seconds_bucket` |
| CNI/network policy agent | the CNI's own metrics (e.g. Cilium agent, Calico felix), `up` |
| ingress/gateway down or erroring | the controller's request metrics (5xx, latency) and `up` |
| certificate expiry (cert-manager, API/kubelet/node certs) | `certmanager_certificate_expiration_timestamp_seconds`, `apiserver_client_certificate_expiration_seconds_bucket`, `kubelet_certificate_manager_*` |
| PVC full | `kubelet_volume_stats_used_bytes`, `kubelet_volume_stats_capacity_bytes` |
| storage system degraded (Longhorn/Ceph/CSI) | `longhorn_*`, `ceph_*`, CSI driver metrics, `kube_persistentvolume_status_phase` |
| backups failing or stale | Velero, Longhorn backup or database-operator backup metrics |
| GitOps sync failing or degraded | `argocd_app_info`, Flux controller metrics |
| crash loops, OOM kills, pending pods | `kube_pod_container_status_*`, `kube_pod_status_phase` |
| quotas and HPAs maxed | `kube_resourcequota`, `kube_horizontalpodautoscaler_status_*` |
| failing jobs/cronjobs | `kube_job_status_failed`, `kube_cronjob_*` |
| the monitoring pipeline itself: collector down | `up` of the collector, its own metrics |
| the monitoring pipeline itself: scrape failures | `up == 0`, `scrape_samples_scraped` |
| the monitoring pipeline itself: remote write failing or dropping | `prometheus_remote_storage_samples_failed_total`, `prometheus_remote_storage_samples_dropped_total`, `otelcol_exporter_send_failed_*` |
| the monitoring pipeline itself: backend ingest limit hit | `cortex_discarded_samples_total`, `loki_discarded_samples_total`, `vm_rows_ignored_total` |
| the monitoring pipeline itself: rule evaluation failing | `prometheus_rule_evaluation_failures_total`, `cortex_prometheus_rule_evaluation_failures_total` |
| the monitoring pipeline itself: Alertmanager down | `up` of Alertmanager, `alertmanager_cluster_members` |
| the monitoring pipeline itself: notifications failing | `alertmanager_notifications_failed_total` |
| the monitoring pipeline itself: log pipeline dropping | `loki_write_dropped_entries_total`, `loki_discarded_samples_total`, `otelcol_exporter_send_failed_log_records_total` |
| outside view (edge, DNS, network outage) | a probe that runs outside the cluster |
| + metrics/log backend down or unhealthy | `up` of the backend components, its ready/ring metrics |
| + dead man's switch | an always-firing alert routed to an external heartbeat |

Rows for a component the cluster does not have (no Longhorn, no Argo CD, a managed control plane without etcd) say `n/a (<why>)` in every column except Owner; do not delete them. `n/a (<why>)` is only for a component that is absent, not for one you could not check.

### How each column is decided

- **Collected:** something scrapes or ships the signal. Offline: a scrape job, ServiceMonitor/PodMonitor/Probe, scrape config or collector pipeline in `rendered/` or the repo selects it (a name in `metrics-used.txt` is only a use, not a collection). `partial (<why>)` when only part is collected (e.g. kubelet but not cAdvisor, one of three control-plane components) or the monitor exists but is disabled in values. Live (adds to the offline result): the job has `up` rows in `live/metrics/` and the key metric name is in the stored names list. A scrape that exists offline but has no `up` row live is `no`, and the finding says the monitor selects nothing (next section).
- **Alert:** at least one rule in `rules/` detects the failure by meaning (read the `expr`). A rule file that the chart disables (`defaultRules.rules.<x>: false`, `prometheusRule.enabled: false`, rules for components not deployed) does not count. Silences that match the alert (live, `alertmanager/`) make the cell `partial (silenced)`. Alert `no` (no rule at all): "Can fire" and "Reaches a person" are both `no (no alert)`, in repo-only runs too; there is nothing to evaluate or route.
- **Can fire:** the rule is loaded and healthy, and every metric name in its `expr` exists in the stored names list. Live only: loaded = the group appears in the `/api/v1/rules` response with `health: ok` and no `lastError`; names = the `label/__name__/values` response. Repo-only runs: `not checked (live phase off)`. Live, but the rules response or the names list is missing or was refused: `not checked (<which, why>)`. The check is at **metric-name level**: a label mismatch (`job="kubelet"` where the real job is `kubelet-metrics`, a wrong `namespace` value, `le` boundaries) is not detected. Say so in a note under the table in your results file; the merge copies it.
- **Reaches a person:** run the amtool route test for the alert's labels (the rule's own `labels`, plus any label a route matches on that the alert can carry through its `by (...)` clause or from external labels): `amtool config routes test --config.file=<work>/alertmanager/<file> alertname=<name> severity=<value> [team=<value> ...]` (`bash <skill-dir>/scripts/tool.sh amtool` gives the path). Offline, the route landing on a real receiver (not `null`, not an empty receiver, not a webhook to a non-existent host) gives `partial (routed to <receiver>; delivery not proven)`. `yes` needs delivery evidence: live counters in `alertmanager/` showing `sent` minus `failed` greater than zero for that integration, or `test-alert.txt` with the owner's answer `arrived`. Route lands on `null`/nothing: `no`. Alertmanager config missing from `alertmanager/`: `not checked (no Alertmanager config in the repo)`.
- **Owner:** per the finding format (`this repo`, `upstream <owner/repo> (vendored)`, `app repo <path or URL>`, `cluster owner`). The place where the fix is made decides it: a vendored chart's default rule is `upstream`.

Every row whose Alert cell is `no` or `partial`, or whose Collected cell is `no`, needs a finding, or is covered by a finding of another row; one finding per root cause (e.g. "no Kubernetes or node alerts at all" is one finding, not twelve). Severity per the scale in `SKILL.md`: a whole class of failure without an alert is High; Critical when the failure takes customers down (node, pod, ingress/gateway, certificate) and nothing else can notice it. The Fix for a missing alert is the PromQL; take it from the `Source` file of the reference alert in `checks/alerts.md` and adapt it to the repo's labels.

## Meta-monitoring

- **Dead man's switch.** An always-firing rule (kube-prometheus `Watchdog`, or `vector(1)`) that a route sends to an **external** heartbeat receiver (a service that alerts when the heartbeat stops), with `repeat_interval` short enough for that service. Check: rule in `rules/`, route test for its labels in `alertmanager/`, receiver type (a webhook to a third party; not `null`, not the same cluster). Watchdog routed to `null` (kube-prometheus default) is no dead man's switch. None: High; Critical if additionally no route reaches a real receiver (no alert can reach anyone). Runbook: https://runbooks.prometheus-operator.dev/runbooks/general/watchdog/. Compare with the assumptions list ("no dead man's switch" in a README is a statement to verify, not a finding).
- **Alerts on the monitoring components.** For every component in the stack summary (metrics backend and its ruler, Alertmanager, collector, log backend, Grafana if used for alerting, kube-state-metrics, node-exporter, the operator): is there a down alert, an error alert and a saturation alert (disk, memory)? The reference alert names are in `checks/alerts.md`. A collector that is down cannot report its own absence, and alerts evaluated by the same backend that is failing do not fire: the dead man's switch is the only thing that catches a dead ruler or Alertmanager; say so in the finding.
- **`absent()` for critical jobs.** `up == 0` does not fire when a target disappears from service discovery. For each critical job (apiserver, kubelet, cAdvisor, kube-state-metrics, node-exporter, CoreDNS, etcd if scraped, the collector, the metrics backend) there should be an `absent(up{job="..."})` or `TargetDown`-style alert on the count. Missing: Medium per class, High if it is the whole class.
- Repo-only rule check that the collector's own metrics are scraped: a chart value that disables the monitor (`serviceMonitor.enabled: false`, `prometheusRule.enabled: false`) on a monitoring component is a finding with `path:line` of the value.

## Monitors that select nothing

Offline, from `rendered/`:

- ServiceMonitor/PodMonitor/Probe `selector.matchLabels` and `namespaceSelector` against the Service/Pod labels and namespaces in `rendered/`; for ServiceMonitors the `endpoints[].port` name against the Service `ports[].name` (a port number where a name is required, or a typo, selects nothing).
- Operator defaults that hide monitors: kube-prometheus-stack `prometheus.prometheusSpec.serviceMonitorSelectorNilUsesHelmValues`, `podMonitorSelectorNilUsesHelmValues`, `probeSelectorNilUsesHelmValues`, `ruleSelectorNilUsesHelmValues` (default `true`: only objects with the release label are picked up), `*NamespaceSelector` fields on the Prometheus/Alertmanager CR.
- Collector discovery config: Alloy `prometheus.operator.servicemonitors` / `podmonitors` selectors and namespaces, `discovery.kubernetes` role, namespaces and selectors; OTel `prometheus` receiver `kubernetes_sd_configs`; relabel `keep`/`drop` rules that remove every target of a job.
- Monitors the collector cannot reach: NetworkPolicies (default-deny ingress) in the target namespace without an allow rule from the scraper's namespace to the metrics port. Reachability is judged offline from the policies; it is never probed.
- A component that ships a monitor but has it switched off in the values (list it, with `path:line`).

Live, only after `guard.txt` says `pass`: each live ServiceMonitor/PodMonitor in `mcp/resources_list-servicemonitors.txt` / `-podmonitors.txt` against `up` per job in `metrics/`: a monitor with no matching job is "selects nothing"; `up == 0` rows are failing scrapes (`sum by (job) (up)` against `count by (job) (up)`). Without a `pass`: `not checked (same-cluster guard: <result>)`.

## Routing, inhibition, silences

From `<work>/alertmanager/` (use `bash <skill-dir>/scripts/tool.sh amtool`; `amtool config routes show --config.file=<file>` prints the tree):

- Routes to `null` or a receiver without integrations: list every matcher that leads there and what alerts match (a catch-all `severity=~"info|none"` to `null` is normal, a `null` route for `severity="critical"` or a namespace is not).
- Receivers that no route reaches: `amtool config routes test --config.file=<file> --verify.receivers=<name> <labels>` exits non-zero when the route does not resolve to `<name>`; also read the route tree for receivers that appear in no `receiver:`.
- Inhibitions that swallow alerts: `inhibit_rules` without `equal`, or with `equal` labels that most alerts lack, a `source_matchers` that matches a long-lived alert (Watchdog, InfoInhibitor), `mute_time_intervals`/`active_time_intervals` that cover everything.
- Long silences (live, `alertmanager/` silences response): active silences ending in more than 30 days, or matching `alertname` with `.*`/`.+` or without any `alertname`. Report silence IDs and matchers; never the comment or `createdBy`. `alerts.md` reports the silence finding itself; here a silence that matches a failure-mode alert only changes that row's Alert cell.
- Severity: Critical when no route reaches a real receiver; High when a severity class (`critical`) goes to `null`; Medium for a swallowing inhibition or a receiver nobody routes to.

## Outside view

An independent probe of what customers use: Blackbox exporter `Probe` objects or scrape jobs, Grafana Synthetic Monitoring, an external uptime service, DNS and certificate checks from outside the cluster. A probe that runs inside the same cluster is `partial (probe runs inside the cluster)`: a network, edge or DNS outage that takes the cluster out also takes the probe out. Nothing found: the outside-view row is `no` and the finding is High (a whole class: ingress, DNS, edge, upstream network). Say what is not known: external services configured outside the repo go under "Not checked" (cannot be seen from the repo).

## Audit and node logs (OWASP K10)

Look at what the log pipeline ships, in the collector config in `rendered/` and the repo, never at the logs:

- **Pod/application logs:** a source for container logs (`loki.source.kubernetes`, `loki.source.file` on `/var/log/pods`, Promtail, Fluent Bit, OTel `filelog`). Kubernetes events only (`loki.source.kubernetes_events`) are not pod logs.
- **Kubernetes audit logs:** the API server runs with an audit policy and a sink (`--audit-policy-file` with `--audit-log-path` or `--audit-webhook-config-file`; on Talos `cluster.apiServer.auditPolicy` and a log destination; on managed clusters the provider's audit log), and the pipeline ships them (a file source for the audit log path, a webhook receiver).
- **Node and system logs:** journal/syslog of kubelet, containerd and the kernel (`loki.source.journal`, `filelog` on `/var/log`, Talos `machine.logging.destinations`).
- **Detection on those logs:** a rule or alert that uses them (e.g. a LogQL ruler rule on audit events); shipping without any consumer is `partial`.

Fill the `OWASP K10` row of the Coverage table: `Golden signals / RED` = `n/a (framework row)`, `USE` = `n/a (framework row)`, `Reference alerts` = the overall result (`yes` only if pod, audit and node logs are shipped and audit logs are consumed; else `partial (<missing>)` or `no`; `not checked (<why>)` for what the repo does not show), `Notes` = `Inadequate Logging And Monitoring: audit logs <state>, node logs <state>, pod logs <state>` plus the finding IDs. Findings: no audit log shipping or no node logs on a multi-user or multi-tenant cluster is High (the evidence for who did what is lost; K10); only pod logs missing is Medium. Policy and shipping are repo facts; whether the policy is applied on the live API server is `not checked` unless `live/` data shows it.

## Not checked

List every row or item you could not decide and why (live phase off, tool missing, config only as fragments, source outside the repo, access denied). A cell without evidence is `not checked`, never `yes`.
