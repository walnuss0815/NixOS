# Check: alerts

Practice: Prometheus alerting practice (https://prometheus.io/docs/practices/alerting/), the mixin alerts and runbooks named in the tables (https://runbooks.prometheus-operator.dev/), golden signals (https://sre.google/sre-book/monitoring-distributed-systems/), USE (https://www.brendangregg.com/usemethod.html), RED (https://grafana.com/blog/2018/08/02/the-red-method-how-to-instrument-your-services/).

Questions: which alerts are missing, and are the alerts that exist well formed and delivered? You read `<work>` only: never the cluster, never a log line, never a secret value. Write `<work>/results/alerts.md` with `## Findings`, `## Coverage` (the Coverage table, one row per detected component; `blind-spots` fills the `OWASP K10` row), and `## Not checked`. Findings use the finding format of `report-template.md` with temporary IDs `alerts-<n>`; the merge assigns the final ones.

## Inputs

- `<work>/rules/`, `<work>/alertmanager/`, `<work>/rendered/`, the stack summary and inventory (which components exist), the repo's CI files.
- Live data only if the live phase ran (`<work>/live/`, see `checks/live.md`): `metrics/` (`/api/v1/rules`, `/api/v1/alerts`), `alertmanager/` (silences, notification counters, `/api/v2/alerts`), `test-alert.txt`. Without it the live-only items are `not checked (live phase off)`.
- Tools: `bash <skill-dir>/scripts/tool.sh pint|promtool|amtool|yq` print a path (exit 1 = not available: that item goes under "Not checked"). Never invent credential values to make a config load.

## 1. Missing alerts

For every component kind in the stack (use the headings of the tables below), compare the repo's loaded rules in `rules/` with the table by **meaning**: an alert with an equivalent expression counts, whatever its name. Not counted: rules a chart switches off (`defaultRules.rules.<x>: false`, `prometheusRule.enabled: false`), rules for a component that is not deployed, and recording rules.

- Components with no table (nginx ingress controller, Fluent Bit, Kafka, databases, a CNI other than Cilium): say so in "Not checked" (no reference list) and judge only the basics (down, errors, saturation).
- One finding per component kind with gaps, listing the missing alert names, not one per alert. Severity per the scale in `SKILL.md`: the whole component kind has no alert is High; some must-haves missing is Medium. Critical only when customer-facing availability has no alert at all (node NotReady, pod not ready/crash loops, ingress or gateway down or 5xx, certificate expiry) and nothing else can notice it (no outside probe, no SLO alert).
- **Fix:** the PromQL. Fetch the `Source` file of the missing alert with `curl -sSf <Source URL>` (the URL is public, never put repo content in a request) and adapt its `expr`, `for` and severity to the repo's labels; or name the mixin and the chart value that deploys it (e.g. `defaultRules`). Each Source is a whole file in its browsing form, not an anchor. To fetch: GitHub, replace `github.com/<o>/<r>/blob/` with `raw.githubusercontent.com/<o>/<r>/`; GitLab (cert-manager), replace `/-/blob/` with `/-/raw/`; Longhorn is an HTML page, read the alert you need from it (`curl -sSfL <URL>`, the page redirects; the HTML is syntax-highlighted, so strip tags with `sed 's/<[^>]*>//g'` and look for the alert name). For `awesome-prometheus-alerts` the file is large: `grep -n -A12 'name: <name>'` the entry in `rules.yml` (the `Alert` cell is its `name:` value) and take its `query`, `for` and `severity`.
- **Coverage table** (header `Component | Golden signals / RED | USE | Reference alerts | Notes`), one row per detected component kind:
  - `Reference alerts`: `yes` (all must-haves present), `partial (n of m; missing <names>)`, `no`, `not checked (<why>)`.
  - `Golden signals / RED`: for request-serving components (API server, ingress/gateway, Mimir/Loki/VictoriaMetrics, Alertmanager, collector pipeline): `yes` if the present alerts cover errors and latency (tags `E`, `L`) and availability (`A`), `partial (<missing>)`, `no`. Resource-only components (node, storage): `n/a (resource-only component)`.
  - `USE`: for resource-bearing components (node, disks and PVCs, etcd, TSDB/object storage, collector memory): `yes` if the present alerts cover saturation (`S`) and errors (`E`), else `partial (<missing>)` or `no`. Pure request-serving components: `n/a (request-serving component)`.
  - `Notes`: finding IDs, and which rules come from which chart or mixin.
- The tags in the `Detects` column: `A` availability or up, `E` errors, `L` latency, `T` traffic or ingest stalled, `S` saturation or capacity, `X` other (expiry, config, staleness).

## 2. Alert quality

Run from the repo root; give every command the absolute `<work>` paths. `<pt>`, `<pint>`, `<am>`, `<yq>` stand for the path that `tool.sh` printed.

- Offline lint: `<pint> --offline --no-color lint <work>/rules/` (`--offline` switches off every check that queries a Prometheus server; `pint version` prints the version). Exit code and each problem with its rule file go into findings (pint `bug` and `fatal` severities as findings, warnings summarised in one). Rule files with LogQL expressions (Loki ruler, `{app="x"} |= "..."`, `count_over_time({...}[5m])`) make pint and promtool fail on syntax; do not report those as bugs, list them under "Not checked" (`LogQL rules: no offline linter`).
- Rule syntax and templates: `<pt> check rules <work>/rules/<file>...` (pass every file; it checks expressions and annotation/label templates). Exit 1 or a `FAILED` line is a finding (Medium; High if the group cannot load at all).
- Rule unit tests: are there test files (`promtool test rules` format: `rule_files:`, `tests:`, `input_series:`; paths like `tests/`, `*_test.yaml`) and does CI run them (`promtool test rules`, `pint ci`/`pint lint`, `mimirtool rules check` in `.github/workflows/`, `.gitlab-ci.yml`, `Makefile`, `.pre-commit-config.yaml`, Argo CD/Flux pre-sync hooks)? Test files that exist: run `<pt> test rules <file>...` (offline, safe). Findings: none exist or CI does not run them is Low (Info for vendored upstream rules, owner is the upstream).
- Labels and annotations, from the rule files: `<yq> -r '.groups[].rules[] | select(has("alert")) | [.alert, (.labels.severity // "-"), (.for // "-"), (.annotations.runbook_url // "-"), (.annotations.summary // .annotations.description // "-")] | @tsv' <work>/rules/*`. Check: a `severity` label from one allowed set (list the values found; a value no route matches goes to the default receiver); `summary` or `description`; `runbook_url` (every page-level alert needs one; mixin alerts have runbooks at https://runbooks.prometheus-operator.dev/); `for` set (an alert without `for` flaps on one bad evaluation; `for: 0s` is fine only for absence and Watchdog-type rules); descriptions that print `{{ $value }}` with the right label names. Hygiene gaps are Low; a missing `severity` on a page-level alert (it falls through to the default route) is Medium.
- Alertmanager config: `<am> check-config <work>/alertmanager/<file>`; a failure caused only by missing secret files or templates is "Not checked" (secrets are not in the repo), any other failure is a finding. A config that exists only as `AlertmanagerConfig` fragments (the operator adds a `namespace` matcher and merges them) cannot be tested as is: assemble what the repo allows or put the check under "Not checked".
- Route tests, one run per label set that matters, `<am> config routes test --config.file=<work>/alertmanager/<file> alertname=<name> severity=<value> [team=<value> ...]` (prints the receiver names): each `severity` value from the rule table above, each `team`/`namespace`/`tenant` label a route matches on, and `alertname=Watchdog`. With `--verify.receivers=<receiver>` the command exits non-zero when the route resolves elsewhere. A paging or critical alert that resolves to `null`, to the default receiver without a real integration, or to nothing is a finding (Critical when no route reaches anyone; High when the `critical` class does not). `amtool config routes show --config.file=<file>` prints the tree for evidence.
- Grouping and repetition: `group_by` set on the root route (without it all alerts of a route share one notification; `[...]` disables grouping), `group_wait`, `group_interval`, `repeat_interval` (the Alertmanager default is 4h; longer on a paging route is Medium: a judgement, not sourced). Read them from the route tree, with the route's own value or the nearest parent's.
- Delivery (live): from `alertmanager/`: `alertmanager_notifications_failed_total` or `cortex_alertmanager_notifications_failed_total` above zero per integration (Medium; High if the integration is the only paging path); `test-alert.txt`: failed up, or sent up without arrival, or not arrived, is a finding (Critical if the receiver is the only paging route and the owner did not receive it). A test alert that arrived is evidence for the "Reaches a person" cell of `blind-spots`, not a finding.
- Noise (live): in the `/api/v1/alerts` response under `metrics/`, alerts firing for days (`activeAt` older than 3 days, excluding `Watchdog` and `InfoInhibitor`): Medium, listed by `alertname` with age and count; permanently firing alerts train people to ignore the pager. Rule groups with `health` other than `ok` or a `lastError` in `/api/v1/rules`: a finding for the rule (rule evaluation is failing, so the alert cannot fire).
- Silences (live): active silences ending in more than 30 days or matching `alertname` with `.*`/`.+` or without `alertname`: Medium. Report the silence ID and matchers, never the comment or `createdBy`.

## 3. Reference alerts

The curated must-have list, per component kind. Every name was checked against the file in `Source` (raw file or runbook page returned HTTP 200 and contained the name; names that could not be found were dropped). Mixin names appear as shipped; Mimir alerts carry the `Mimir` prefix of its mixin. `awesome-prometheus-alerts` entries (the `rules.yml` below) are community rules named by their `name:` field, not alert names; the same list is rendered at https://samber.github.io/awesome-prometheus-alerts/rules/. Pick the entry by meaning; the PromQL is in the Source file.

### Kubernetes: nodes, control plane, workloads

| Alert | Detects | Source |
|---|---|---|
| `KubeNodeNotReady` | A: node NotReady | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/kubelet.libsonnet |
| `KubeNodeUnreachable` | A: node unreachable (taint) | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/kubelet.libsonnet |
| `KubeNodePressure` | S: disk, memory or PID pressure condition | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/kubelet.libsonnet |
| `KubeletDown` | A: kubelet gone from target discovery | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/kubelet.libsonnet |
| `KubeletPlegDurationHigh` | L: kubelet PLEG slow | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/kubelet.libsonnet |
| `KubeAPIDown` | A: API server gone from target discovery | https://github.com/prometheus-operator/kube-prometheus/blob/main/manifests/kubernetesControlPlane-prometheusRule.yaml |
| `KubeAPIErrorBudgetBurn` | E, L: API server error/latency budget burn | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/kube_apiserver.libsonnet |
| `KubeAPITerminatedRequests` | S: API server terminates requests (overload) | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/kube_apiserver.libsonnet |
| `KubeAggregatedAPIDown` | A: aggregated API unavailable | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/kube_apiserver.libsonnet |
| `KubeClientCertificateExpiration` | X: client certificate presented to the API server expires | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/kube_apiserver.libsonnet |
| `KubeletClientCertificateExpiration` | X: kubelet client certificate expires | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/kubelet.libsonnet |
| `KubeletServerCertificateExpiration` | X: kubelet server certificate expires | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/kubelet.libsonnet |
| `KubeSchedulerDown` | A: scheduler gone from target discovery | https://github.com/prometheus-operator/kube-prometheus/blob/main/manifests/kubernetesControlPlane-prometheusRule.yaml |
| `KubeControllerManagerDown` | A: controller manager gone from target discovery | https://github.com/prometheus-operator/kube-prometheus/blob/main/manifests/kubernetesControlPlane-prometheusRule.yaml |
| `KubePodCrashLooping` | E: container restarting repeatedly | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/apps_alerts.libsonnet |
| `KubePodNotReady` | A: pod Pending or not ready | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/apps_alerts.libsonnet |
| `KubeContainerWaiting` | A: container stuck waiting (image pull, config) | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/apps_alerts.libsonnet |
| `KubeDeploymentReplicasMismatch` | A: Deployment below desired replicas | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/apps_alerts.libsonnet |
| `KubeDeploymentRolloutStuck` | A: rollout does not progress | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/apps_alerts.libsonnet |
| `KubeStatefulSetReplicasMismatch` | A: StatefulSet below desired replicas | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/apps_alerts.libsonnet |
| `KubeDaemonSetRolloutStuck` | A: DaemonSet pods missing or not ready | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/apps_alerts.libsonnet |
| `KubeJobFailed` | E: Job failed (also CronJob runs) | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/apps_alerts.libsonnet |
| `KubeJobNotCompleted` | A: Job runs too long | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/apps_alerts.libsonnet |
| `KubeHpaMaxedOut` | S: HPA at max replicas | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/apps_alerts.libsonnet |
| `KubeHpaReplicasMismatch` | A: HPA cannot reach desired replicas | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/apps_alerts.libsonnet |
| `KubePdbNotEnoughHealthyPods` | A: PodDisruptionBudget cannot be met | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/apps_alerts.libsonnet |
| `KubeQuotaAlmostFull` | S: ResourceQuota nearly full | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/resource_alerts.libsonnet |
| `KubeQuotaExceeded` | S: ResourceQuota exceeded | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/resource_alerts.libsonnet |
| `KubeCPUOvercommit` | S: CPU requests exceed what survives a node loss | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/resource_alerts.libsonnet |
| `KubeMemoryOvercommit` | S: memory requests exceed what survives a node loss | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/resource_alerts.libsonnet |
| `CPUThrottlingHigh` | S: CPU throttling of containers | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/resource_alerts.libsonnet |
| `KubeStateMetricsListErrors` | E: kube-state-metrics list errors (silent data loss) | https://github.com/kubernetes/kube-state-metrics/blob/master/jsonnet/kube-state-metrics-mixin/alerts.libsonnet |
| `KubeStateMetricsWatchErrors` | E: kube-state-metrics watch errors | https://github.com/kubernetes/kube-state-metrics/blob/master/jsonnet/kube-state-metrics-mixin/alerts.libsonnet |
| `Kubernetes Container oom killer` | E: container OOM killed | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Kubernetes CronJob failing` | E: CronJob run failing | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |

`KubeAPIDown`, `KubeSchedulerDown`, `KubeControllerManagerDown` are generated by the mixin's `absent_alert` helper (`<Component>Down`); the rendered kube-prometheus rules show the literal names. On managed control planes the scheduler and controller manager are not scraped: the rows are `n/a (managed control plane)`.

### Kubernetes: DNS and CNI

| Alert | Detects | Source |
|---|---|---|
| `CoreDNS Panic Count` | E: CoreDNS panics | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `CoreDNS SERVFAIL Error Rate High` | E: SERVFAIL share of responses | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `CoreDNS High Query Latency` | L: slow DNS queries | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `CoreDNS Forward All Upstreams Broken` | A: no upstream resolver works | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Cilium agent unreachable nodes` | A: Cilium nodes unreachable | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Cilium agent failing controllers` | E: Cilium controllers failing | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Cilium agent endpoint failures` | E: endpoint failures | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Cilium agent high drop rate` | E: dropped packets | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Cilium operator exhausted IPAM IPs` | S: pod IP addresses exhausted | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |

### Node (node-exporter)

| Alert | Detects | Source |
|---|---|---|
| `NodeFilesystemSpaceFillingUp` | S: filesystem fills within hours | https://github.com/prometheus/node_exporter/blob/master/docs/node-mixin/alerts/alerts.libsonnet |
| `NodeFilesystemAlmostOutOfSpace` | S: filesystem nearly full | https://github.com/prometheus/node_exporter/blob/master/docs/node-mixin/alerts/alerts.libsonnet |
| `NodeFilesystemFilesFillingUp` | S: inodes fill | https://github.com/prometheus/node_exporter/blob/master/docs/node-mixin/alerts/alerts.libsonnet |
| `NodeFilesystemAlmostOutOfFiles` | S: inodes nearly exhausted | https://github.com/prometheus/node_exporter/blob/master/docs/node-mixin/alerts/alerts.libsonnet |
| `NodeClockSkewDetected` | X: clock offset | https://github.com/prometheus/node_exporter/blob/master/docs/node-mixin/alerts/alerts.libsonnet |
| `NodeClockNotSynchronising` | X: time sync stopped | https://github.com/prometheus/node_exporter/blob/master/docs/node-mixin/alerts/alerts.libsonnet |
| `NodeMemoryHighUtilization` | S: memory nearly used | https://github.com/prometheus/node_exporter/blob/master/docs/node-mixin/alerts/alerts.libsonnet |
| `NodeFileDescriptorLimit` | S: file descriptors near limit | https://github.com/prometheus/node_exporter/blob/master/docs/node-mixin/alerts/alerts.libsonnet |
| `NodeNetworkReceiveErrs` | E: receive errors on an interface | https://github.com/prometheus/node_exporter/blob/master/docs/node-mixin/alerts/alerts.libsonnet |
| `NodeNetworkTransmitErrs` | E: transmit errors on an interface | https://github.com/prometheus/node_exporter/blob/master/docs/node-mixin/alerts/alerts.libsonnet |
| `NodeHighNumberConntrackEntriesUsed` | S: conntrack table nearly full | https://github.com/prometheus/node_exporter/blob/master/docs/node-mixin/alerts/alerts.libsonnet |
| `NodeRAIDDegraded` | E: RAID array degraded | https://github.com/prometheus/node_exporter/blob/master/docs/node-mixin/alerts/alerts.libsonnet |
| `NodeSystemdServiceFailed` | E: systemd unit failed | https://github.com/prometheus/node_exporter/blob/master/docs/node-mixin/alerts/alerts.libsonnet |

Node down is `KubeNodeNotReady` and `TargetDown` (see Prometheus and meta-monitoring); node-exporter has no "node down" alert of its own.

### etcd

| Alert | Detects | Source |
|---|---|---|
| `etcdMembersDown` | A: member unreachable | https://github.com/etcd-io/etcd/blob/main/contrib/mixin/alerts/alerts.libsonnet |
| `etcdInsufficientMembers` | A: quorum at risk | https://github.com/etcd-io/etcd/blob/main/contrib/mixin/alerts/alerts.libsonnet |
| `etcdNoLeader` | A: no leader | https://github.com/etcd-io/etcd/blob/main/contrib/mixin/alerts/alerts.libsonnet |
| `etcdHighNumberOfLeaderChanges` | E: leader flapping | https://github.com/etcd-io/etcd/blob/main/contrib/mixin/alerts/alerts.libsonnet |
| `etcdHighFsyncDurations` | L: slow WAL fsync (disk) | https://github.com/etcd-io/etcd/blob/main/contrib/mixin/alerts/alerts.libsonnet |
| `etcdHighCommitDurations` | L: slow backend commit | https://github.com/etcd-io/etcd/blob/main/contrib/mixin/alerts/alerts.libsonnet |
| `etcdDatabaseQuotaLowSpace` | S: DB near its quota | https://github.com/etcd-io/etcd/blob/main/contrib/mixin/alerts/alerts.libsonnet |
| `etcdExcessiveDatabaseGrowth` | S: DB grows fast | https://github.com/etcd-io/etcd/blob/main/contrib/mixin/alerts/alerts.libsonnet |
| `etcdGRPCRequestsSlow` | L: slow gRPC requests | https://github.com/etcd-io/etcd/blob/main/contrib/mixin/alerts/alerts.libsonnet |
| `etcdMemberCommunicationSlow` | L: slow peer traffic | https://github.com/etcd-io/etcd/blob/main/contrib/mixin/alerts/alerts.libsonnet |

### Prometheus and meta-monitoring (also for agents that ship to Mimir or Thanos)

| Alert | Detects | Source |
|---|---|---|
| `Watchdog` | X: dead man's switch, always firing; must reach an external heartbeat | https://github.com/prometheus-operator/kube-prometheus/blob/main/jsonnet/kube-prometheus/components/mixin/alerts/general.libsonnet |
| `TargetDown` | A: scrape targets of a job down | https://github.com/prometheus-operator/kube-prometheus/blob/main/jsonnet/kube-prometheus/components/mixin/alerts/general.libsonnet |
| `InfoInhibitor` | X: inhibits `info` alerts (check it does not hide others) | https://github.com/prometheus-operator/kube-prometheus/blob/main/jsonnet/kube-prometheus/components/mixin/alerts/general.libsonnet |
| `Prometheus job missing` | A: a job disappeared (`absent(up{job=...})`) | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `PrometheusBadConfig` | E: config reload failed | https://github.com/prometheus/prometheus/blob/main/documentation/prometheus-mixin/alerts.libsonnet |
| `PrometheusNotConnectedToAlertmanagers` | A: no Alertmanager discovered | https://github.com/prometheus/prometheus/blob/main/documentation/prometheus-mixin/alerts.libsonnet |
| `PrometheusErrorSendingAlertsToAnyAlertmanager` | E: alerts cannot be sent | https://github.com/prometheus/prometheus/blob/main/documentation/prometheus-mixin/alerts.libsonnet |
| `PrometheusNotificationQueueRunningFull` | S: alert queue full | https://github.com/prometheus/prometheus/blob/main/documentation/prometheus-mixin/alerts.libsonnet |
| `PrometheusNotIngestingSamples` | T: nothing ingested | https://github.com/prometheus/prometheus/blob/main/documentation/prometheus-mixin/alerts.libsonnet |
| `PrometheusRuleFailures` | E: rule evaluation fails | https://github.com/prometheus/prometheus/blob/main/documentation/prometheus-mixin/alerts.libsonnet |
| `PrometheusMissingRuleEvaluations` | L: evaluations skipped | https://github.com/prometheus/prometheus/blob/main/documentation/prometheus-mixin/alerts.libsonnet |
| `PrometheusRemoteStorageFailures` | E: remote write fails | https://github.com/prometheus/prometheus/blob/main/documentation/prometheus-mixin/alerts.libsonnet |
| `PrometheusRemoteWriteBehind` | L: remote write lags | https://github.com/prometheus/prometheus/blob/main/documentation/prometheus-mixin/alerts.libsonnet |
| `PrometheusTargetLimitHit` | S: scrape `target_limit` hit | https://github.com/prometheus/prometheus/blob/main/documentation/prometheus-mixin/alerts.libsonnet |
| `PrometheusScrapeSampleLimitHit` | S: scrape `sample_limit` hit (samples dropped) | https://github.com/prometheus/prometheus/blob/main/documentation/prometheus-mixin/alerts.libsonnet |
| `PrometheusOutOfOrderTimestamps` | E: samples rejected as out of order | https://github.com/prometheus/prometheus/blob/main/documentation/prometheus-mixin/alerts.libsonnet |
| `PrometheusTSDBCompactionsFailing` | E: TSDB compaction fails | https://github.com/prometheus/prometheus/blob/main/documentation/prometheus-mixin/alerts.libsonnet |
| `KubePersistentVolumeFillingUp` | S: the PVC under Prometheus/Mimir/Loki fills | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/storage_alerts.libsonnet |

### Mimir (also: the Mimir ruler and Mimir Alertmanager)

| Alert | Detects | Source |
|---|---|---|
| `MimirRequestErrors` | E: 5xx on any route | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirRequestLatency` | L: slow requests | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirIngesterUnhealthy` | A: ingester unhealthy in the ring | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirIngesterReachingSeriesLimit` | S: tenant series limit near (ingest limit hit) | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirIngesterReachingTenantsLimit` | S: tenants limit near | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirDistributorInflightRequestsHigh` | S: distributor inflight limit near | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirIngesterNotShippingBlocks` | E: blocks not uploaded to object storage | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirIngesterTSDBWALWritesFailed` | E: WAL writes fail | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirStoreGatewayHasNotSyncTheBucket` | E: store-gateway not synced | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirBucketIndexNotUpdated` | X: bucket index stale | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirCompactorNotRunningCompaction` | X: compaction stalled | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirCompactorHasRunOutOfDiskSpace` | S: compactor disk full | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirKVStoreFailure` | E: ring KV store errors | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirBadRuntimeConfig` | E: runtime config does not load | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirAllocatingTooMuchMemory` | S: memory near limit | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirRolloutStuck` | A: rollout does not finish | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirRulerTooManyFailedPushes` | E: ruler cannot write results | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirRulerTooManyFailedQueries` | E: rule queries fail | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirRulerMissedEvaluations` | L: rule evaluations missed | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirAlertmanagerSyncConfigsFailing` | E: Alertmanager tenant configs do not load | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirAlertmanagerReplicationFailing` | E: Alertmanager state replication fails | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |
| `MimirAlertmanagerPersistStateFailing` | E: Alertmanager state not persisted | https://github.com/grafana/mimir/blob/main/operations/mimir-mixin-compiled/alerts.yaml |

The Mimir mixin has no alert on discarded samples (`cortex_discarded_samples_total`, per tenant and reason): a gap to note when the stack shows tenants near their limits.

### VictoriaMetrics

| Alert | Detects | Source |
|---|---|---|
| `TooManyRestarts` | A: restarts | https://github.com/VictoriaMetrics/VictoriaMetrics/blob/master/deployment/docker/rules/alerts-health.yml |
| `RowsRejectedOnIngestion` | E: ingestion rejects rows | https://github.com/VictoriaMetrics/VictoriaMetrics/blob/master/deployment/docker/rules/alerts-health.yml |
| `ConcurrentInsertsHitTheLimit` | S: insert concurrency limit hit | https://github.com/VictoriaMetrics/VictoriaMetrics/blob/master/deployment/docker/rules/alerts-health.yml |
| `DiskRunsOutOfSpaceIn3Days` | S: disk fills within 3 days | https://github.com/VictoriaMetrics/VictoriaMetrics/blob/master/deployment/docker/rules/alerts-single-node.yml |
| `DiskRunsOutOfSpace` | S: disk nearly full | https://github.com/VictoriaMetrics/VictoriaMetrics/blob/master/deployment/docker/rules/alerts-single-node.yml |
| `TooHighChurnRate` | S: series churn | https://github.com/VictoriaMetrics/VictoriaMetrics/blob/master/deployment/docker/rules/alerts-single-node.yml |
| `TooHighSlowInsertsRate` | S: slow inserts (cache too small) | https://github.com/VictoriaMetrics/VictoriaMetrics/blob/master/deployment/docker/rules/alerts-single-node.yml |
| `RequestErrorsToAPI` | E: API errors | https://github.com/VictoriaMetrics/VictoriaMetrics/blob/master/deployment/docker/rules/alerts-single-node.yml |
| `DiskRunsOutOfSpaceIn3Days` (cluster) | S: as above, cluster version (`alerts-cluster.yml`) | https://github.com/VictoriaMetrics/VictoriaMetrics/blob/master/deployment/docker/rules/alerts-cluster.yml |
| `PersistentQueueIsDroppingData` | E: vmagent drops data | https://github.com/VictoriaMetrics/VictoriaMetrics/blob/master/deployment/docker/rules/alerts-vmagent.yml |
| `TooManyScrapeErrors` | E: scrape errors | https://github.com/VictoriaMetrics/VictoriaMetrics/blob/master/deployment/docker/rules/alerts-vmagent.yml |
| `TooManyRemoteWriteErrors` | E: remote write errors | https://github.com/VictoriaMetrics/VictoriaMetrics/blob/master/deployment/docker/rules/alerts-vmagent.yml |
| `ScrapePoolHasNoTargets` | A: a scrape job selects nothing | https://github.com/VictoriaMetrics/VictoriaMetrics/blob/master/deployment/docker/rules/alerts-vmagent.yml |
| `SeriesLimitHourReached` | S: series limit hit | https://github.com/VictoriaMetrics/VictoriaMetrics/blob/master/deployment/docker/rules/alerts-vmagent.yml |
| `AlertingRulesError` | E: alerting rules fail | https://github.com/VictoriaMetrics/VictoriaMetrics/blob/master/deployment/docker/rules/alerts-vmalert.yml |
| `RecordingRulesError` | E: recording rules fail | https://github.com/VictoriaMetrics/VictoriaMetrics/blob/master/deployment/docker/rules/alerts-vmalert.yml |
| `AlertmanagerErrors` | E: vmalert cannot reach Alertmanager | https://github.com/VictoriaMetrics/VictoriaMetrics/blob/master/deployment/docker/rules/alerts-vmalert.yml |
| `ConfigurationReloadFailure` | E: vmalert config reload fails | https://github.com/VictoriaMetrics/VictoriaMetrics/blob/master/deployment/docker/rules/alerts-vmalert.yml |

### Alertmanager

| Alert | Detects | Source |
|---|---|---|
| `AlertmanagerFailedReload` | E: config reload failed | https://github.com/prometheus/alertmanager/blob/main/doc/alertmanager-mixin/alerts.libsonnet |
| `AlertmanagerMembersInconsistent` | A: cluster members missing | https://github.com/prometheus/alertmanager/blob/main/doc/alertmanager-mixin/alerts.libsonnet |
| `AlertmanagerFailedToSendAlerts` | E: notifications fail for an integration | https://github.com/prometheus/alertmanager/blob/main/doc/alertmanager-mixin/alerts.libsonnet |
| `AlertmanagerClusterFailedToSendAlerts` | E: cluster-wide notification failures | https://github.com/prometheus/alertmanager/blob/main/doc/alertmanager-mixin/alerts.libsonnet |
| `AlertmanagerConfigInconsistent` | E: members run different configs | https://github.com/prometheus/alertmanager/blob/main/doc/alertmanager-mixin/alerts.libsonnet |
| `AlertmanagerClusterDown` | A: most members down | https://github.com/prometheus/alertmanager/blob/main/doc/alertmanager-mixin/alerts.libsonnet |
| `AlertmanagerClusterCrashlooping` | A: members crash looping | https://github.com/prometheus/alertmanager/blob/main/doc/alertmanager-mixin/alerts.libsonnet |

### prometheus-operator

| Alert | Detects | Source |
|---|---|---|
| `PrometheusOperatorNotReady` | A: operator not ready | https://github.com/prometheus-operator/prometheus-operator/blob/main/jsonnet/mixin/alerts/alerts.libsonnet |
| `PrometheusOperatorReconcileErrors` | E: reconcile errors | https://github.com/prometheus-operator/prometheus-operator/blob/main/jsonnet/mixin/alerts/alerts.libsonnet |
| `PrometheusOperatorSyncFailed` | E: a resource failed to sync | https://github.com/prometheus-operator/prometheus-operator/blob/main/jsonnet/mixin/alerts/alerts.libsonnet |
| `PrometheusOperatorRejectedResources` | E: monitors or rules rejected | https://github.com/prometheus-operator/prometheus-operator/blob/main/jsonnet/mixin/alerts/alerts.libsonnet |
| `PrometheusOperatorListErrors` | E: list errors | https://github.com/prometheus-operator/prometheus-operator/blob/main/jsonnet/mixin/alerts/alerts.libsonnet |
| `PrometheusOperatorWatchErrors` | E: watch errors | https://github.com/prometheus-operator/prometheus-operator/blob/main/jsonnet/mixin/alerts/alerts.libsonnet |
| `ConfigReloaderSidecarErrors` | E: config-reloader sidecar fails (rules or config stale) | https://github.com/prometheus-operator/prometheus-operator/blob/main/jsonnet/mixin/alerts/alerts.libsonnet |

### Loki

| Alert | Detects | Source |
|---|---|---|
| `LokiRequestErrors` | E: 5xx rate | https://github.com/grafana/loki/blob/main/production/loki-mixin-compiled/alerts.yaml |
| `LokiRequestPanics` | E: panics | https://github.com/grafana/loki/blob/main/production/loki-mixin-compiled/alerts.yaml |
| `LokiRequestLatency` | L: slow requests | https://github.com/grafana/loki/blob/main/production/loki-mixin-compiled/alerts.yaml |
| `LokiCompactorHasNotSuccessfullyRunCompaction` | X: compaction stalled (retention stops) | https://github.com/grafana/loki/blob/main/production/loki-mixin-compiled/alerts.yaml |
| `LokiTooManyCompactorsRunning` | E: more than one compactor | https://github.com/grafana/loki/blob/main/production/loki-mixin-compiled/alerts.yaml |

The Loki mixin has no alert on discarded samples (`loki_discarded_samples_total`) or on a failing log pipeline (`loki_write_dropped_entries_total`): note the gap in the log-pipeline-dropping row of `blind-spots`.

### Collector (Alloy, OpenTelemetry Collector)

| Alert | Detects | Source |
|---|---|---|
| `UnhealthyComponents` | E: Alloy components unhealthy | https://github.com/grafana/alloy/blob/main/operations/alloy-mixin/rendered/alerts/alloy_controller.yaml |
| `SlowComponentEvaluations` | L: Alloy evaluations slow (stale targets) | https://github.com/grafana/alloy/blob/main/operations/alloy-mixin/rendered/alerts/alloy_controller.yaml |
| `ClusterNotConverging` | A: Alloy cluster not converging | https://github.com/grafana/alloy/blob/main/operations/alloy-mixin/rendered/alerts/alloy_clustering.yaml |
| `ClusterNodeUnhealthy` | A: Alloy cluster node unhealthy | https://github.com/grafana/alloy/blob/main/operations/alloy-mixin/rendered/alerts/alloy_clustering.yaml |
| `OtelcolExporterFailedMetrics` | E: metric points not exported | https://github.com/grafana/alloy/blob/main/operations/alloy-mixin/rendered/alerts/alloy_otelcol.yaml |
| `OtelcolExporterFailedLogs` | E: log records not exported | https://github.com/grafana/alloy/blob/main/operations/alloy-mixin/rendered/alerts/alloy_otelcol.yaml |
| `OtelcolExporterFailedSpans` | E: spans not exported | https://github.com/grafana/alloy/blob/main/operations/alloy-mixin/rendered/alerts/alloy_otelcol.yaml |
| `OtelcolReceiverRefusedMetrics` | E: receiver refuses metric points | https://github.com/grafana/alloy/blob/main/operations/alloy-mixin/rendered/alerts/alloy_otelcol.yaml |
| `Grafana Alloy service down` | A: Alloy down | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `OpenTelemetry Collector down` | A: collector down | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `OpenTelemetry Collector high memory usage` | S: collector memory | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `OpenTelemetry Collector exporter queue nearly full` | S: exporter queue fills (data loss next) | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `OpenTelemetry Collector exporter failed metric points` | E: metric points not exported | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `OpenTelemetry Collector exporter failed log records` | E: log records not exported | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `OpenTelemetry Collector receiver refused metric points` | E: receiver refuses data | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `PrometheusRemoteStorageFailures` (Alloy `prometheus.remote_write`) | E: remote write failing, when the collector exposes the `prometheus_remote_storage_*` metrics | https://github.com/prometheus/prometheus/blob/main/documentation/prometheus-mixin/alerts.libsonnet |
| `Promtail request errors` | E: Promtail errors (Promtail is EOL: a finding for `capacity`) | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Promtail file not being tailed` | X: log files not read | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |

No sourced reference list exists for Fluent Bit or Vector: say so under "Not checked".

### cert-manager

| Alert | Detects | Source |
|---|---|---|
| `CertManagerCertExpirySoon` | X: certificate close to expiry (renewal failed) | https://gitlab.com/uneeq-oss/cert-manager-mixin/-/blob/master/alerts/certificates.libsonnet |
| `CertManagerCertNotReady` | E: certificate not ready | https://gitlab.com/uneeq-oss/cert-manager-mixin/-/blob/master/alerts/certificates.libsonnet |
| `CertManagerHittingRateLimits` | E: ACME rate limits | https://gitlab.com/uneeq-oss/cert-manager-mixin/-/blob/master/alerts/certificates.libsonnet |
| `CertManagerAbsent` | A: cert-manager metrics missing | https://gitlab.com/uneeq-oss/cert-manager-mixin/-/blob/master/alerts/absent.libsonnet |

### Argo CD and Flux

| Alert | Detects | Source |
|---|---|---|
| `ArgoCdAppSyncFailed` | E: sync failed | https://github.com/adinhodovic/argo-cd-mixin/blob/main/alerts/alerts.libsonnet |
| `ArgoCdAppUnhealthy` | A: application degraded | https://github.com/adinhodovic/argo-cd-mixin/blob/main/alerts/alerts.libsonnet |
| `ArgoCdAppOutOfSync` | X: drift or stuck sync | https://github.com/adinhodovic/argo-cd-mixin/blob/main/alerts/alerts.libsonnet |
| `ArgoCdClusterConnectionError` | A: managed cluster unreachable | https://github.com/adinhodovic/argo-cd-mixin/blob/main/alerts/alerts.libsonnet |
| `ArgoCdGitRequestErrors` | E: Git fetch errors | https://github.com/adinhodovic/argo-cd-mixin/blob/main/alerts/alerts.libsonnet |
| `ArgoCdNotificationDeliveryFailed` | E: Argo CD notifications fail | https://github.com/adinhodovic/argo-cd-mixin/blob/main/alerts/alerts.libsonnet |
| `Flux Kustomization Failure` | E: Kustomization not ready | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Flux HelmRelease Failure` | E: HelmRelease not ready | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Flux Source Issue` | E: source (Git, Helm, OCI) not ready | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Flux Image Issue` | E: image automation not ready | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |

Argo CD controllers down are `TargetDown`/`absent(up{job=...})`; the Flux entries need Flux's metrics or kube-state-metrics custom-resource state to be collected (a blind-spots "Collected" question).

### Storage: Longhorn, Ceph, CSI, backups, object storage

| Alert | Detects | Source |
|---|---|---|
| `LonghornVolumeStatusCritical` | A: volume faulted | https://longhorn.io/docs/latest/monitoring/alert-rules-example/ |
| `LonghornVolumeStatusWarning` | A: volume degraded | https://longhorn.io/docs/latest/monitoring/alert-rules-example/ |
| `LonghornNodeDown` | A: Longhorn node offline | https://longhorn.io/docs/latest/monitoring/alert-rules-example/ |
| `LonghornNodeStorageWarning` | S: node storage nearly full | https://longhorn.io/docs/latest/monitoring/alert-rules-example/ |
| `LonghornDiskStorageWarning` | S: disk nearly full | https://longhorn.io/docs/latest/monitoring/alert-rules-example/ |
| `LonghornVolumeActualSpaceUsedWarning` | S: volume nearly full | https://longhorn.io/docs/latest/monitoring/alert-rules-example/ |
| `Longhorn backup failed` | E: backup failed | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Longhorn volume backup too old` | X: backup stale | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Ceph health error` | A: cluster in HEALTH_ERR | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Ceph OSD Down` | A: OSD down | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Ceph monitor quorum at risk` | A: MON quorum at risk | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Ceph OSD near full` | S: OSD nearly full | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Ceph pool near full` | S: pool nearly full | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Ceph slow ops` | L: slow operations | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `KubePersistentVolumeFillingUp` | S: PVC fills within days (any CSI driver) | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/storage_alerts.libsonnet |
| `KubePersistentVolumeInodesFillingUp` | S: PVC inodes fill | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/storage_alerts.libsonnet |
| `KubePersistentVolumeErrors` | E: PV in Failed or Pending phase | https://github.com/kubernetes-monitoring/kubernetes-mixin/blob/master/alerts/storage_alerts.libsonnet |
| `Kubernetes PersistentVolumeClaim pending` | A: PVC not bound | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Velero backup failed` | E: backup failed | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Velero no recent successful backup` | X: backup stale | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Velero backup storage location unavailable` | A: backup target unreachable | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Minio cluster disk offline` | A: MinIO disk offline (object storage of Mimir/Loki) | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Minio disk space usage` | S: MinIO space | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |

### Ingress and gateway

| Alert | Detects | Source |
|---|---|---|
| `Traefik service down` | A: service has no healthy backend | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Traefik high HTTP 5xx error rate service` | E: 5xx share | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Traefik certificate expiring imminently` | X: certificate expires | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Traefik config reload failure` | E: config reload failed | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Envoy server not live` | A: Envoy not live | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Envoy high downstream HTTP 5xx error rate` | E: 5xx to clients | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Envoy no healthy upstream` | A: no healthy upstream | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Envoy SSL certificate expiring soon` | X: certificate expires | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `HAproxy has no alive backends` | A: no live backend | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `HAProxy high HTTP 5xx error rate backend` | E: 5xx share | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |

Latency and traffic of the edge belong to the SLO check; here the must-haves are down, 5xx and certificate expiry. For other controllers (nginx, Contour, Gateway implementations) use the same four meanings.

### Blackbox (outside view)

| Alert | Detects | Source |
|---|---|---|
| `Blackbox probe failed` | A: probe fails (endpoint down from the prober's side) | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Blackbox probe HTTP failure` | E: HTTP status outside 2xx/3xx | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Blackbox SSL certificate will expire soon` | X: certificate expires | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Blackbox SSL certificate expired` | X: certificate expired | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Blackbox slow probe` | L: slow probe | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |
| `Blackbox configuration reload failure` | E: prober config reload failed | https://github.com/samber/awesome-prometheus-alerts/blob/master/_data/rules.yml |

A blackbox prober inside the cluster only counts as an outside view when the probe path leaves the cluster (public DNS name, public IP); say which in the Notes cell.

## Not checked

List every item you could not decide and why: tool missing (`tool.sh` exit 1), Alertmanager config only as fragments, LogQL rule files, components without a reference list, live-only items with the live phase off, `amtool` or `pint` failures caused by missing secrets. A component or check that was not examined says `not checked (<why>)` in the Coverage table, never `yes`.
