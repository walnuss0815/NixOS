# Report template

Fill every section, in this order. Empty sections say "None" — never drop a section.

## Finding format

Each check writes findings to its results file in exactly this shape:

```markdown
### <ID>. <Title>

- **Severity:** Critical | High | Medium | Low | Info
- **Practice:** the practice it breaks, with its reference (golden
  signals, USE, RED, SRE workbook, Prometheus alerting practice, mixin
  alert name, Loki label practice, OWASP K10, ...)
- **Owner:** this repo | upstream <owner/repo> (vendored) | app repo
  <path or URL> | cluster owner
- **Evidence:** repo: the source `path:line` in the audited repo (a
  file under `<work>`, e.g. `rendered/...`, only as a secondary
  reference); live: the request line and a short redacted excerpt of
  the response, quoted inline, never only a `<work>` path (`<work>` is
  deleted after the run)
- **Impact:** what goes unnoticed or breaks, and for whom (customers,
  all tenants, operators)
- **Fix:** the concrete change and the file; for missing alerts the
  PromQL; for SLOs a sketch with the target marked "proposal"
```

IDs: `C1`, `H1`, `M1`, `L1`, `I1`, ... per severity, assigned at merge. In the report, findings are demoted to `#### <ID>. <Title>` under the `### <severity>` headings.

## Table ownership

Each check writes the rows of the tables it owns into its results file, with the header rows below. Everything else is the merge's job (`SKILL.md` step 7).

- Failure modes: `checks/blind-spots.md`
- Forecast: `checks/capacity.md`
- Capacity: `checks/capacity.md`
- SLOs: `checks/slo.md`
- Unused data: `checks/usage.md`
- Coverage: `checks/alerts.md` (all component rows); `checks/blind-spots.md` fills the `OWASP K10` row

## Cell vocabulary

Table cells that state a result are one of: `yes`, `no`, `no (<why>)` (e.g. `no (no alert)`), `partial (<why>)`, `not checked (<why>)`, `n/a (<why>)`. `n/a` means the component or failure mode does not exist in the audited stack, or the column does not apply to this component kind, so it is neither a gap nor missing evidence. Never "covered" or an empty cell for something that was not checked. "Can fire" is checked at metric-name level only (rule loaded and healthy, every metric name it uses exists); say so in the report. Repo-only runs: `not checked (live phase off)`.

## Report

```markdown
# Observability audit: <repo name>

- **Repository:** <path or URL>, commit <sha>
- **Date:** YYYY-MM-DD
- **Stack:** <stack summary, one line per layer>
- **Method:** how each render was produced (tool and command, Jsonnet
  TLAs, chart dependencies), one line per render
- **Live phase:** ran | not run
- **Test alert:** not sent | sent, arrived | sent, not confirmed

## Summary

| Critical | High | Medium | Low | Info |
|---|---|---|---|---|
| n | n | n | n | n |

Top 5: one line each, ID and title.

## Failure modes

| Failure | Collected | Alert | Can fire | Reaches a person | Owner |
|---|---|---|---|---|---|

One row per failure mode (minimum rows in `checks/blind-spots.md`). Cells use the vocabulary above; Owner is as in the finding format.

## Forecast

| Resource | Limit | Now | Growth/day | Full in |
|---|---|---|---|---|

Growth from 7-day live data; a repo-only run shows "unknown".

## Capacity

| Component | Requests | Limits | Live use | Estimate | Fits |
|---|---|---|---|---|---|

One row per observability component. Fits uses the cell vocabulary.

## SLOs

| User journey | SLI data | SLO | Burn-rate alerts | Period fits retention | Owner |
|---|---|---|---|---|---|

SLO targets that are not in the repo are marked "proposal".

## Findings

### Critical
### High
### Medium
### Low
### Info

## Unused data

Biggest unused metrics (by job) and log streams, with the method and its blind spots (ad-hoc Explore use, external consumers).

## Coverage

| Component | Golden signals / RED | USE | Reference alerts | Notes |
|---|---|---|---|---|
| OWASP K10 | | | | Inadequate Logging And Monitoring |

One row per component, then the `OWASP K10` row. Cells use the vocabulary above.

## Not checked

One bullet per item: what, and why (live phase off, access denied, tool missing, source unreachable, check without result, ...).

## References

The URLs the findings cite.
```
