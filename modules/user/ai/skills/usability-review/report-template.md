# Report template

Keep the order. An empty section says "None".

## Finding

Inspectors leave out ID and severity; both are given in the final report (`C1`, `H1`, `M1`, `L1`, `I1`). Describe the user's problem in the title, not the missing feature: "New people can't tell that saving worked", not "No toast".

```markdown
### <ID>. <Title>

- **Use cases:** <numbers>, <interface>
- **What happens:** <what the user does, sees and wrongly believes>
- **Evidence:** <screenshot link, log step, command with output, or `path:line`>
- **Basis:** observed (<n> of <m> testers) | inspected | from code
- **Fix:** <concrete change and where, the smallest that solves it>
```

## Report

```markdown
# Usability review: <name>

- **Reviewed:** <repo or URL, commit or version>, YYYY-MM-DD
- **For:** <audience and personas, one line each>
- **Parts:** inspection, live test (ran | not run), documentation (ran | not run)
- **Size:** <small | medium | large>, <n> use cases

## Summary

<Three to five sentences: can people do what the application is for, what stops them most, what to fix first.>

| Critical | High | Medium | Low | Info |
|---|---|---|---|---|

Fix first: <up to 5 findings, one line each, by benefit compared with effort>

## Use cases

| # | Use case | Persona | Result | Steps (tester / shortest) | Findings |
|---|---|---|---|---|---|

<Result: reached | with difficulty | not reached | false success | inspected only. Name the use cases left out. The ranking is an assumption of this review.>

## Findings

<by severity, `#### ` per finding>

## Documentation

<Getting started: reached or not, steps, repairs, command run time. Use cases without documentation.>

## What works well

<Up to 5 things to keep, with evidence.>

## Limits

- AI testers took the role of users. They read and try more than people do, so real users will have problems that are missing here. The results don't replace a test with about five real users.
- Dropped after checking: <n> findings.
- Not tested: <what and why>
```
