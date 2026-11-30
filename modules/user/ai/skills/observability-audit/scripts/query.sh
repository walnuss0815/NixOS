#!/usr/bin/env bash
# Read-only client for monitoring APIs: every request is checked against a
# built-in allowlist before anything is sent.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: bash query.sh probe <url>
       bash query.sh collect --out <dir> [--kubeconfig <path>] [--context <ctx>]
            [--tenant <id>] --target <spec>... <requests.tsv>
       bash query.sh test-alert --out <dir> [--kubeconfig <path>]
            [--context <ctx>] [--tenant <id>] --target <spec> --label <k>=<v>...
       bash query.sh --self-test | --help

probe       One GET without credentials, no redirects, 10 s; prints
            "<http_code>\t<url>" (000 = unreachable). Only URLs without
            query, fragment or userinfo whose path is / or ends in
            /-/healthy, /-/ready, /ready, /api/health, /api/search,
            /metrics, /api/v1/status/buildinfo, /api/v2/status or
            /loki/api/v1/status/buildinfo.
collect     Sends every request of <requests.tsv> (GET only) and writes to
            <dir>: index.tsv (n, target, path, params, http_status, bytes,
            seconds) and the bodies as <n>.json. http_status is the HTTP
            code or timeout, too_large, error.
test-alert  POSTs one alert (startsAt now, endsAt now + 5 min) with the
            given labels to an Alertmanager target (kind am); alertname is
            required. Prints the HTTP code; one row in <dir>/index.tsv.

Target spec: <name>=<kind>,<namespace>/<service>:<port>[/<prefix>]
               kubectl port-forward on 127.0.0.1, needs --kubeconfig
             <name>=<kind>,<http(s)://host[:port][/prefix]>
               direct
Kinds:       prom mimir vm am loki tempo (mimir needs its prefix,
             e.g. /prometheus)
Requests:    one per line, tab-separated:
               <target-name> <path> [<param>=<value> ...]
             "#" lines and empty lines are skipped; at most 300 requests.
             Paths are relative to the target's prefix. Parameters other
             than match[] and label_names[] at most once.
Bounds:      query_range: start, end, step required, end-start <= 7 d,
             step >= 1h. series: match[] required (and limit for prom,
             mimir, vm). Loki series and index/volume_range: <= 7 d.
             start/end: Unix time or RFC 3339. limit: 1 to 10000.
             /api/v1/alerts bodies without .data.alerts are dropped
             (status error).
--tenant     sent as X-Scope-OrgID.

Exit codes: 0 done (HTTP errors are rows, not failures), 1 tool missing or
port-forward failed, 2 bad usage, 3 a request was refused (nothing sent).
EOF
}

bad() {
  echo "query.sh: $*" >&2
  exit 2
}

refuse() {
  echo "query.sh: refused: $*" >&2
  exit 3
}

label_re='[a-zA-Z_][a-zA-Z0-9_]*'

# allowed <kind> <method> <path>: path without the target's prefix.
allowed() {
  local kind=$1 method=$2 path=$3
  # The path is pasted into the URL: no query, fragment, userinfo or port.
  [[ $path =~ ^/[A-Za-z0-9_/]+$ ]] || return 1
  # The only write: test-alert's POST.
  if [ "$method" = POST ]; then
    [ "$kind" = am ] && [ "$path" = /api/v2/alerts ]
    return
  fi
  [ "$method" = GET ] || return 1
  case $kind in
    prom | mimir | vm)
      [[ $path =~ ^/api/v1/label/$label_re/values$ ]] && return 0
      case $path in
        /api/v1/query | /api/v1/query_range | /api/v1/series | /api/v1/labels | \
          /api/v1/rules | /api/v1/alerts | /api/v1/status/tsdb | \
          /api/v1/status/flags | /api/v1/status/runtimeinfo | /api/v1/status/buildinfo) return 0 ;;
      esac
      case $kind:$path in
        mimir:/api/v1/cardinality/label_names | mimir:/api/v1/cardinality/label_values | \
          mimir:/api/v1/cardinality/active_series | \
          vm:/api/v1/status/metric_names_stats | vm:/api/v1/status/top_queries) return 0 ;;
      esac
      ;;
    am)
      case $path in /api/v2/status | /api/v2/alerts | /api/v2/silences | /api/v2/receivers) return 0 ;; esac
      ;;
    loki)
      [[ $path =~ ^/loki/api/v1/label/$label_re/values$ ]] && return 0
      case $path in
        /loki/api/v1/labels | /loki/api/v1/series | /loki/api/v1/index/stats | \
          /loki/api/v1/index/volume | /loki/api/v1/index/volume_range | /loki/api/v1/rules) return 0 ;;
      esac
      ;;
    tempo)
      case $path in /api/status/buildinfo | /api/v2/search/tags) return 0 ;; esac
      ;;
  esac
  return 1
}

# At the root, Mimir's /api/v1/alerts is its Alertmanager config API
# (receiver secrets).
prefix_ok() {
  [ "$1" != mimir ] || [ -n "$2" ]
}

# epoch <value> <kind>: Unix seconds as the backend reads them, from Unix
# time or RFC 3339. Loki, like its parseTimestamp, reads integers of more
# than 10 digits as nanoseconds and values with "." as float seconds.
epoch() {
  local v=$1
  # At most 8999999999999999999: above int64 the shell's arithmetic wraps.
  if [[ $v =~ ^([0-9]{1,18}|[0-8][0-9]{18})(\.[0-9]+)?$ ]]; then
    if [ "$2" = loki ] && [[ $v != *.* ]] && [ ${#v} -gt 10 ]; then
      echo $((10#$v / 1000000000))
    else
      echo $((10#${v%%.*}))
    fi
  elif [[ $v =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$ ]]; then
    date -u -d "$v" +%s 2>/dev/null
  else
    return 1
  fi
}

# Float seconds or a Prometheus duration such as 1h30m.
seconds() {
  local v=$1 s=0 n
  if [[ $v =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
    echo $((10#${v%%.*}))
    return
  fi
  [[ $v =~ ^([0-9]+(ms|[smhdwy]))+$ ]] || return 1
  while [[ $v =~ ^([0-9]+)(ms|[smhdwy])(.*)$ ]]; do
    n=$((10#${BASH_REMATCH[1]}))
    case ${BASH_REMATCH[2]} in
      ms) n=$((n / 1000)) ;; m) n=$((n * 60)) ;; h) n=$((n * 3600)) ;;
      d) n=$((n * 86400)) ;; w) n=$((n * 604800)) ;; y) n=$((n * 31536000)) ;;
    esac
    s=$((s + n))
    v=${BASH_REMATCH[3]}
  done
  echo "$s"
}

# check_request <kind> <path> [<param>=<value>...]: prints why a GET is
# refused and returns 1.
check_request() {
  local kind=$1 path=$2 p start='' end='' step='' match='' limit='' s e
  local -A seen=()
  shift 2
  allowed "$kind" GET "$path" || { echo "path not allowed for kind '$kind'"; return 1; }
  for p in "$@"; do
    [[ $p =~ ^[a-zA-Z_][a-zA-Z0-9_]*(\[\])?= ]] || { echo "bad parameter '$p'"; return 1; }
    # Backends read the first of duplicate parameters, the checks below the last.
    case ${p%%=*} in
      'match[]' | 'label_names[]') ;;
      *)
        [ -z "${seen[${p%%=*}]:-}" ] || { echo "duplicate parameter '${p%%=*}'"; return 1; }
        seen[${p%%=*}]=1
        ;;
    esac
    case ${p%%=*} in
      start) start=${p#*=} ;;
      end) end=${p#*=} ;;
      step) step=${p#*=} ;;
      'match[]') match=1 ;;
      limit) limit=${p#*=} ;;
    esac
  done
  # limit=0 means no limit; the server builds the whole result before sending.
  if [ -n "$limit" ] && ! [[ $limit =~ ^([1-9][0-9]{0,3}|10000)$ ]]; then
    echo "limit not within 1 to 10000"
    return 1
  fi
  # A week at 1h steps keeps range queries cheap for the querier.
  case $path in
    /api/v1/query_range)
      [ -n "$start" ] && [ -n "$end" ] && [ -n "$step" ] || { echo "query_range needs start, end and step"; return 1; }
      p=$(seconds "$step") || { echo "bad step '$step'"; return 1; }
      [ "$p" -ge 3600 ] || { echo "step below 1h"; return 1; }
      ;;
    /api/v1/series | /loki/api/v1/series)
      [ -n "$match" ] || { echo "series needs match[]"; return 1; }
      [ "$path" = /loki/api/v1/series ] || [ -n "$limit" ] || { echo "series needs limit"; return 1; }
      ;;
  esac
  case $path in
    /api/v1/query_range | /loki/api/v1/series | /loki/api/v1/index/volume_range)
      # Loki defaults to a short window when start is absent.
      [ -n "$start" ] || return 0
      if ! s=$(epoch "$start" "$kind") || ! e=$(epoch "${end:-now}" "$kind"); then
        echo "bad start or end"
        return 1
      fi
      [ $((e - s)) -ge 0 ] && [ $((e - s)) -le 604800 ] || { echo "window not within 0 to 7 days"; return 1; }
      ;;
  esac
}

# probe_ok <url>: only status/health paths, no query, fragment or userinfo.
probe_ok() {
  [[ $1 =~ ^https?://[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._~/-]*)?$ ]] || return 1
  local path=${BASH_REMATCH[2]:-/}
  case $path/ in */./* | */../*) return 1 ;; esac
  case $path in
    / | */-/healthy | */-/ready | */ready | */api/health | */api/search | */metrics | \
      */api/v1/status/buildinfo | */api/v2/status) return 0 ;;
  esac
  return 1
}

tests=0
failed=0
expect() {
  local want=$1 got=allowed
  shift
  "$@" >/dev/null || got=refused
  tests=$((tests + 1))
  if [ "$got" != "$want" ]; then
    failed=$((failed + 1))
    echo "fail: $got, want $want: $*"
  fi
}

self_test() {
  local kind path url
  local w0=start=2026-11-01T00:00:00Z w7=end=2026-11-08T00:00:00Z w8=end=2026-11-08T00:00:01Z
  for kind in prom mimir vm; do
    for path in /api/v1/query /api/v1/query_range /api/v1/series /api/v1/labels \
      /api/v1/label/__name__/values /api/v1/rules /api/v1/alerts \
      /api/v1/status/tsdb /api/v1/status/flags /api/v1/status/runtimeinfo /api/v1/status/buildinfo; do
      expect allowed allowed "$kind" GET "$path"
    done
  done
  for path in label_names label_values active_series; do
    expect allowed allowed mimir GET "/api/v1/cardinality/$path"
  done
  for path in metric_names_stats top_queries; do
    expect allowed allowed vm GET "/api/v1/status/$path"
  done
  for path in status alerts silences receivers; do
    expect allowed allowed am GET "/api/v2/$path"
  done
  for path in labels label/job/values series index/stats index/volume index/volume_range rules; do
    expect allowed allowed loki GET "/loki/api/v1/$path"
  done
  expect allowed allowed tempo GET /api/status/buildinfo
  expect allowed allowed tempo GET /api/v2/search/tags
  expect allowed allowed am POST /api/v2/alerts

  expect refused allowed prom POST /api/v1/query
  expect refused allowed loki GET /loki/api/v1/query_range
  expect refused allowed loki GET /loki/api/v1/query
  expect refused allowed loki GET /loki/api/v1/tail
  expect refused allowed prom GET /api/v1/status/config
  expect refused allowed prom GET /api/v1/admin/tsdb/delete_series
  expect refused allowed prom GET /api/v1/../admin/tsdb/snapshot
  expect refused allowed prom GET '/api/v1/label/a;b/values'
  expect refused allowed am GET /api/v1/alerts
  expect refused allowed tempo GET /api/v2/search/tag/x/values
  expect refused allowed foo GET /api/v1/query
  expect refused allowed prom GET /api/v1/cardinality/label_names
  expect refused allowed am PUT /api/v2/alerts
  for kind in prom mimir vm; do
    expect refused allowed "$kind" GET '/api/v1/status/config?:/api/v1/query'
    expect refused allowed "$kind" GET '/api/v1/admin/tsdb/delete_series?x=:/api/v1/labels'
    expect refused allowed "$kind" GET '@evil.example:/api/v1/query'
    expect refused allowed "$kind" GET 'x:/api/v1/query'
    expect refused allowed "$kind" GET '/api/v1/query#x'
    expect refused allowed "$kind" GET 'api/v1/query'
  done
  expect refused allowed loki GET '/loki/api/v1/labels?x=1'
  expect refused allowed am POST '/api/v2/alerts#x'
  expect refused check_request vm '/api/v1/admin/tsdb/delete_series?x=:/api/v1/labels' 'match[]=up'
  expect refused check_request prom '/x?:/api/v1/query_range' 'query=up' "$w0" "$w8" step=1

  expect allowed check_request prom /api/v1/query 'query=up'
  expect allowed check_request prom /api/v1/query_range 'query=up' "$w0" "$w7" step=1h
  expect allowed check_request vm /api/v1/query_range 'query=up' start=1764547200 end=1765152000 step=3600
  expect refused check_request prom /api/v1/query_range 'query=up' "$w0" "$w8" step=1h
  expect refused check_request prom /api/v1/query_range 'query=up' "$w0" "$w7" step=59m
  expect refused check_request mimir /api/v1/query_range 'query=up' "$w0" "$w7" step=1800
  expect refused check_request prom /api/v1/query_range 'query=up' "$w0" "$w7"
  expect allowed check_request prom /api/v1/series 'match[]=up' limit=100
  expect refused check_request prom /api/v1/series limit=100
  for kind in prom mimir vm; do
    expect refused check_request "$kind" /api/v1/series 'match[]=up'
  done
  expect allowed check_request loki /loki/api/v1/series 'match[]={job="a"}' "$w0" "$w7"
  expect refused check_request loki /loki/api/v1/series 'start=2026-11-01T00:00:00Z'
  expect refused check_request loki /loki/api/v1/series 'match[]={job="a"}' "$w0" "$w8"
  expect allowed check_request loki /loki/api/v1/index/volume_range 'query={job="a"}' \
    start=1764547200000000000 end=1765152000000000000
  expect refused check_request loki /loki/api/v1/index/volume_range 'query={job="a"}' "$w0" "$w8"
  expect refused check_request prom /api/v1/query 'bad name=x'
  # Loki reads >10 digits as nanoseconds: 10000000000 is 1970 + 10 s.
  expect refused check_request loki /loki/api/v1/series 'match[]={job="a"}' start=10000000000 "$w7"
  expect refused check_request loki /loki/api/v1/series 'match[]={job="a"}' start=10000000000
  expect allowed check_request loki /loki/api/v1/series 'match[]={job="a"}' start=1764547200.5 end=1765152000
  expect refused check_request loki /loki/api/v1/series 'match[]={job="a"}' start=1764547200.5 end=1765152001
  expect refused check_request prom /api/v1/query_range 'query=up' start=10000000000 "$w7" step=1h
  expect refused check_request prom /api/v1/query_range 'query=up' start=2026-11-08T00:00:00Z \
    end=2026-11-01T00:00:00Z step=1h
  expect refused check_request prom /api/v1/query_range 'query=up' start=1.2.3 "$w7" step=1h
  # Backends read the first of duplicate parameters.
  expect refused check_request prom /api/v1/query_range 'query=up' start=2020-01-01T00:00:00Z "$w0" "$w7" step=1h
  expect refused check_request prom /api/v1/query_range 'query=up' "$w0" "$w7" step=1s step=1h
  expect allowed check_request prom /api/v1/series 'match[]=up' 'match[]=down' limit=100
  expect allowed check_request mimir /api/v1/cardinality/label_values 'label_names[]=a' 'label_names[]=b'
  # VM reads 1y as now minus a year; GNU date as a clock time.
  local soon=end=$(($(date -u +%s) + 86400))
  expect refused check_request vm /api/v1/query_range 'query=up' start=1y "$soon" step=1h
  expect refused check_request vm /api/v1/query_range 'query=up' start=14d "$soon" step=1h
  expect allowed check_request prom /api/v1/query_range 'query=up' start=2026-11-01T01:00:00.5+01:00 "$w7" step=1h
  expect refused check_request prom /api/v1/series 'match[]=up' limit=999999999
  expect refused check_request prom /api/v1/series 'match[]=up' limit=0
  expect allowed check_request prom /api/v1/series 'match[]=up' limit=10000
  expect refused prefix_ok mimir ''
  expect allowed prefix_ok mimir /prometheus
  expect allowed prefix_ok prom ''
  expect refused allowed prom GET /api/v1/targets

  for url in http://h/ http://h http://h:9090/-/healthy http://h/-/ready http://h:3100/ready \
    http://h/api/health http://h/api/search http://h/metrics http://h/api/v1/status/buildinfo \
    https://h.example/prometheus/api/v1/status/buildinfo http://h/api/v2/status \
    http://h/loki/api/v1/status/buildinfo; do
    expect allowed probe_ok "$url"
  done
  for url in 'http://h/api/v1/status/buildinfo?x=1' 'http://h/metrics#x' 'http://u:p@h/metrics' \
    'http://h/api/v1/admin/tsdb/delete_series?match[]=up' http://h/api/v1/admin/tsdb/delete_series \
    http://h/api/v1/status/config ftp://h/ http://h/x/../ 'http://h/metrics;x' h/metrics \
    http://h/ingester/shutdown/ http://h/flush/ http://h/loki/api/v1/delete/; do
    expect refused probe_ok "$url"
  done

  if [ "$failed" -gt 0 ]; then
    echo "failed $failed of $tests"
    return 1
  fi
  echo "ok $tests"
}

case ${1:-} in
  -h | --help) usage; exit 0 ;;
  --self-test) self_test; exit ;;
  probe)
    [ $# -eq 2 ] || { usage >&2; exit 2; }
    probe_ok "$2" || refuse "probe of '$2': only status and health paths, no query, fragment or userinfo"
    # -q: no ~/.curlrc, which could add redirects, credentials or a method.
    code=$(curl -q -s --proto =http,https -o /dev/null -w '%{http_code}' --max-time 10 "$2" || true)
    printf '%s\t%s\n' "${code:-000}" "$2"
    exit 0
    ;;
  collect | test-alert) mode=$1; shift ;;
  *) usage >&2; exit 2 ;;
esac

out='' kubeconfig='' context='' tenant='' file=''
specs=()
labels=()
while [ $# -gt 0 ]; do
  case $1 in
    --out | --kubeconfig | --context | --tenant | --target | --label)
      [ $# -ge 2 ] || bad "$1 needs a value" ;;&
    --out) out=$2; shift 2 ;;
    --kubeconfig) kubeconfig=$2; shift 2 ;;
    --context) context=$2; shift 2 ;;
    --tenant) tenant=$2; shift 2 ;;
    --target) specs+=("$2"); shift 2 ;;
    --label) labels+=("$2"); shift 2 ;;
    -*) bad "unknown option $1" ;;
    *)
      [ "$mode" = collect ] && [ -z "$file" ] || bad "unexpected argument '$1'"
      file=$1
      shift
      ;;
  esac
done
[ -n "$out" ] || bad "--out is required"
[ ${#specs[@]} -gt 0 ] || bad "--target is required"
[ -z "$tenant" ] || [[ $tenant =~ ^[[:graph:]]+$ ]] || bad "bad tenant"

# --- targets ----------------------------------------------------------------
declare -A kinds=() bases=() svcs=() prefixes=()
prefix_re='((/[A-Za-z0-9._~-]+)*)'
for spec in "${specs[@]}"; do
  [[ $spec =~ ^([A-Za-z0-9_-]+)=([a-z]+),(.+)$ ]] || bad "bad target '$spec'"
  name=${BASH_REMATCH[1]} kind=${BASH_REMATCH[2]} rest=${BASH_REMATCH[3]}
  case $kind in prom | mimir | vm | am | loki | tempo) ;; *) bad "unknown kind '$kind' in '$spec'" ;; esac
  [ -z "${kinds[$name]:-}" ] || bad "duplicate target '$name'"
  if [[ $rest =~ ^(https?://[A-Za-z0-9.-]+(:[0-9]+)?)$prefix_re$ ]]; then
    bases[$name]=${BASH_REMATCH[1]}
    prefix=${BASH_REMATCH[3]}
  elif [[ $rest =~ ^([a-z0-9-]+/[a-z0-9.-]+:[0-9]+)$prefix_re$ ]]; then
    [ -n "$kubeconfig" ] || bad "target '$name' needs --kubeconfig"
    svcs[$name]=${BASH_REMATCH[1]}
    prefix=${BASH_REMATCH[2]}
  else
    bad "bad target '$spec'"
  fi
  case $prefix/ in */./* | */../*) bad "bad prefix in '$spec'" ;; esac
  prefix_ok "$kind" "$prefix" || bad "target '$name': kind mimir needs its prefix (/prometheus)"
  kinds[$name]=$kind
  prefixes[$name]=$prefix
done

# --- requests (all checked before anything is sent) ---------------------------
req_target=()
req_path=()
req_params=()
if [ "$mode" = collect ]; then
  [ -n "$file" ] && [ -r "$file" ] || bad "requests file missing or unreadable"
  ln=0
  while IFS= read -r line || [ -n "$line" ]; do
    ln=$((ln + 1))
    line=${line%$'\r'}
    [[ $line =~ ^[[:space:]]*(#|$) ]] && continue
    IFS=$'\t' read -r -a f <<<"$line"
    name=${f[0]} path=${f[1]:-}
    [ -n "${kinds[$name]:-}" ] || refuse "line $ln: unknown target '$name'"
    prefix=${prefixes[$name]}
    [ -n "$prefix" ] && [[ $path == "$prefix"/* ]] && path=${path#"$prefix"}
    why=$(check_request "${kinds[$name]}" "$path" "${f[@]:2}") || refuse "line $ln: $why: $line"
    req_target+=("$name")
    req_path+=("$path")
    req_params+=("$(printf '%s\t' "${f[@]:2}")")
  done <"$file"
  # 300 requests per run bound what the agent has to read back.
  [ ${#req_target[@]} -le 300 ] || refuse "${#req_target[@]} requests, at most 300"
  [ ${#req_target[@]} -gt 0 ] || bad "no requests in $file"
else
  [ ${#specs[@]} -eq 1 ] || bad "test-alert takes one --target"
  name=${!kinds[*]}
  allowed "${kinds[$name]}" POST /api/v2/alerts || refuse "test-alert needs a target of kind am"
  alertname=
  for l in "${labels[@]}"; do
    [[ $l =~ ^$label_re=.+$ ]] || bad "bad label '$l'"
    [[ $l == alertname=* ]] && alertname=1
  done
  [ -n "$alertname" ] || bad "--label alertname=<name> is required"
fi

# --- tools and forwards -------------------------------------------------------
here=$(cd "$(dirname "$0")" && pwd)
jq=$(bash "$here/tool.sh" jq) || exit 1
mkdir -p "$out"
out=$(cd "$out" && pwd)

pids=()
cpid=
cleanup() {
  [ -z "$cpid" ] || kill "$cpid" 2>/dev/null || true
  rm -f "$out/.raw" "$out/.w"
  for p in "${pids[@]+"${pids[@]}"}"; do kill "$p" 2>/dev/null || true; done
  for p in "${pids[@]+"${pids[@]}"}"; do wait "$p" 2>/dev/null || true; done
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

used=("${req_target[@]}")
[ "$mode" = collect ] || used=("$name")
declare -A urls=()
i=0
for name in "${used[@]}"; do
  key=${svcs[$name]:-}
  [ -n "$key" ] && [ -z "${urls[$key]:-}" ] || continue
  kubectl=${kubectl:-$(bash "$here/tool.sh" kubectl)} || exit 1
  ns=${key%%/*} svc=${key#*/}
  log=$out/.pf-$i.log
  "$kubectl" --kubeconfig "$kubeconfig" ${context:+--context "$context"} -n "$ns" \
    port-forward "svc/${svc%:*}" ":${svc##*:}" --address 127.0.0.1 >"$log" 2>&1 &
  pids+=($!)
  port=
  for _ in $(seq 150); do
    port=$(sed -n 's/^Forwarding from 127\.0\.0\.1:\([0-9]*\) .*/\1/p' "$log" | head -1)
    [ -n "$port" ] || ! kill -0 "${pids[-1]}" 2>/dev/null && break
    sleep 0.1
  done
  if [ -z "$port" ]; then
    echo "query.sh: port-forward to $key failed or not ready within 15 s:" >&2
    cat "$log" >&2
    exit 1
  fi
  urls[$key]=http://127.0.0.1:$port
  i=$((i + 1))
done

base_url() {
  local key=${svcs[$1]:-}
  if [ -n "$key" ]; then echo "${urls[$key]}${prefixes[$1]}"; else echo "${bases[$1]}${prefixes[$1]}"; fi
}

hdr=()
[ -z "$tenant" ] || hdr=(-H "X-Scope-OrgID: $tenant")
# fetch <body-file> <url> <curl args...>: sets status, bytes, secs.
# 30 s and 20 MiB per request protect a small querier and bound what the
# agent reads back.
fetch() {
  local body=$1 url=$2 rc=0 code
  shift 2
  curl -q -sSg --proto =http,https --noproxy 127.0.0.1,localhost --max-time 30 --max-filesize 20971520 \
    -o "$body" -w '%{http_code} %{time_total}' "${hdr[@]}" "$@" "$url" >"$out/.w" 2>>"$out/curl.err" &
  cpid=$!
  wait "$cpid" || rc=$?
  cpid=
  read -r code secs <"$out/.w" || true
  case $rc in 0) status=$code ;; 28) status=timeout ;; 63) status=too_large ;; *) status=error ;; esac
  [ "$rc" = 0 ] || rm -f "$body"
  bytes=0
  [ ! -e "$body" ] || bytes=$(wc -c <"$body")
}

printf 'n\ttarget\tpath\tparams\thttp_status\tbytes\tseconds\n' >"$out/index.tsv"

if [ "$mode" = test-alert ]; then
  now=$(date -u +%s)
  # shellcheck disable=SC2016 # $ARGS, $s and $e are jq variables.
  alert=$("$jq" -nc --arg s "$(date -u -d "@$now" +%Y-%m-%dT%H:%M:%SZ)" \
    --arg e "$(date -u -d "@$((now + 300))" +%Y-%m-%dT%H:%M:%SZ)" '
    [{labels: ($ARGS.positional | map(capture("^(?<k>[^=]+)=(?<v>.*)$") | {(.k): .v}) | add),
      annotations: {summary: "observability-audit test alert, safe to ignore"},
      startsAt: $s, endsAt: $e}]' --args "${labels[@]}")
  fetch "$out/1.json" "$(base_url "$name")/api/v2/alerts" \
    -X POST -H 'Content-Type: application/json' --data-binary "$alert"
  printf '1\t%s\t/api/v2/alerts\t%s\t%s\t%s\t%s\n' "$name" "$(IFS=,; echo "${labels[*]}")" \
    "$status" "$bytes" "$secs" >>"$out/index.tsv"
  echo "test-alert: $status"
  echo "index: $out/index.tsv"
  exit 0
fi

declare -A counts=()
for n in "${!req_target[@]}"; do
  name=${req_target[$n]} path=${req_path[$n]} kind=${kinds[${req_target[$n]}]}
  IFS=$'\t' read -r -a params <<<"${req_params[$n]}"
  case $path in
    /api/v1/query | /api/v1/query_range)
      t=timeout=25s
      for p in "${params[@]}"; do [[ $p != timeout=* ]] || t=; done
      [ -z "$t" ] || params+=("$t")
      ;;
  esac
  args=(-G)
  for p in "${params[@]}"; do args+=(--data-urlencode "$p"); done
  body=$out/$((n + 1)).json
  filter=
  case $kind:$path in
    # Alertmanager's status embeds its config: only non-config fields are kept.
    am:/api/v2/status) filter='{cluster, versionInfo, uptime}' ;;
    # Anything else (Mimir's Alertmanager config API) is not kept.
    *:/api/v1/alerts) filter='select(.data.alerts | type == "array")' ;;
  esac
  if [ -n "$filter" ]; then
    fetch "$out/.raw" "$(base_url "$name")$path" "${args[@]}"
    if [[ $status == 2?? ]] && ! "$jq" -e "$filter" "$out/.raw" >"$body" 2>/dev/null; then
      status=error
    fi
    [[ $status == 2?? ]] || rm -f "$body"
    rm -f "$out/.raw"
    bytes=0
    [ ! -e "$body" ] || bytes=$(wc -c <"$body")
  else
    fetch "$body" "$(base_url "$name")$path" "${args[@]}"
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' $((n + 1)) "$name" "$path" "$(IFS='&'; echo "${params[*]}")" \
    "$status" "$bytes" "$secs" >>"$out/index.tsv"
  counts[$status]=$((${counts[$status]:-0} + 1))
done

summary=
for s in $(printf '%s\n' "${!counts[@]}" | sort); do summary+=" $s: ${counts[$s]},"; done
echo "requests: ${#req_target[@]} (${summary# }" | sed 's/,$/)/'
echo "index: $out/index.tsv"
