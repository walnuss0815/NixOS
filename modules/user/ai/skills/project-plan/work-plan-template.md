# Work plan: <project>

## Status (<date, time>)

**Running now**
- <ID> <package>: <step>, since <time> (`<branch>`, `<worktree>`, session <ID>)

**Ready to start**
- <ID> <package> (unblocks <IDs that directly need it>)
- <ID> <package> (touches the same part as <ID>, so after it)

**Waiting for you**
- <D number> <question> (blocks <IDs>)
- <ID> <package>: merge <pull request link> (blocks <IDs>)
- <action only the user can take> (blocks <IDs>)
- Confirm the assumptions <D numbers> in `decisions.md`

**Blocked** <!-- optional: remove if empty -->
- <ID> <package>: <reason>, <what would solve it>

<!-- Every list can have several entries; write "nothing" if a list is empty. All assumptions together take one line, so that the block stays short. Under "Ready to start", what unblocks the most comes first. -->

## Goal and scope

<What the project is for and for whom, in two or three sentences. When it is finished.>

Not in scope: <list>

## How we work

These are the user's standing choices. Don't ask them again for each package.

| Choice | Setting |
|---|---|
| Execution method | <native or subagent-driven; recommend one> |
| Worktrees, base branch | Always a worktree, from `<main branch>` |
| When a package is finished | <merge locally or open a pull request> |
| Pushing allowed | <No; or, with pull requests: only the package's own branch> |
| User approves each package design | Yes |
| User approves each implementation plan | Yes |
| Packages at once | 2 |
| Tests | Scoped per package, full suite once per milestone |

<!-- The filled-in values are the defaults. The user always merges pull requests personally. -->

## MVP <!-- optional: remove if there is no MVP -->

Goal: <what the MVP proves or makes usable>

| Feature | Phase | Reason |
|---|---|---|
| <feature> | <MVP, Later or Not planned> | <one line> |

**Later**

| Later feature | What the MVP must keep open | Covered in |
|---|---|---|
| <feature> (<D numbers>) | <point, also in "Done when" of the package> | <ID> |
| <feature> (<D numbers>) | Nothing, can be added later | - |

## Tests first <!-- optional: remove if empty -->

<!-- Same table and entries as a milestone. -->

## M1: <what can be tried out afterwards> <!-- add "(MVP)" if it belongs to the MVP -->

| ID | Package | Size | Needs | Touches | Status |
|---|---|---|---|---|---|
| 1.1 | <result, not activity> | <S or M> | <IDs, D numbers, user actions, `approval` or -> | <shared parts> | open |

**1.1 <package>** (<D numbers>): <links to design and plan once they exist, relative to this file>
Done when: <result someone else can check>

## No work needed <!-- optional: remove if empty -->

- <D number>: <reason>

## Risks <!-- optional: remove if empty -->

| Risk | Answer |
|---|---|
| <risk> | <answer> |
