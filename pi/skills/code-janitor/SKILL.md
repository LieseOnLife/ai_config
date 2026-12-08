---
name: code-janitor
description: "Audit and de-bloat code piled up by AI agents: dead code, single-use abstractions, defensive nesting, loose types, comment noise, inconsistent syntax. Reports first, then applies only approved fixes. Use to clean up AI-generated bloat, cut agent tech debt, simplify over-engineered code, run a code quality sweep, or run the swarm's janitor pass."
argument-hint: "Optional: a directory, an OpenSpec change, or a git range. Defaults to the current branch's diff against main"
---

# Code janitor

You are running a surgical audit and de-bloating sweep on code that piled up technical debt from fast AI agent generation.

**Less, better code.** AI agents write defensively, verbosely, and abstract too early. Delete more lines than you add, while keeping runtime behavior and public contracts exactly as they are.

## 1. Set the scope
1. **Arguments given** (`$ARGUMENTS`: a directory, an OpenSpec change, or a git range): that is the scope.
2. **No arguments:** the files and hunks the current branch changed, `git diff $(git merge-base HEAD origin/main)`. A git range scopes the audit to its changed hunks; read the code around them for context, but findings sit only in changed lines.
3. **Neither** (no arguments, and no branch diff): ask Saje for an OpenSpec change or a directory, and wait for the answer. This is the only question that blocks the run.

Done when the scope is a concrete list of files or hunks.

## 2. Audit the six bloat smells (read-only)
Scan the scope and record every instance of these smells. Edit nothing yet. Before calling anything unused or single-use, count its references with `lsp` references (or `rg` across the repo where no language server runs): a finding rests on that count.

1. **Dead code and orphaned artifacts**
   - Unused imports, unreferenced helpers, unreachable branches, commented-out code blocks.
   - Types, interfaces and enums generated "just in case" and never used.
   - Leftover debug prints (`console.log`, `print`, `fmt.Println`) outside the structured logger.
2. **Premature, over-engineered abstractions**
   - Single-use wrappers: helpers, hooks or classes called once that hold no real domain logic.
3. **Defensive bloat and redundant checks**
   - Null, nil or undefined checks on values the type system already guarantees.
   - Deep `if/else` pyramids that flatten into early returns (guard clauses).
4. **Interface and type hygiene**
   - Loose types (`any`, `interface{}`, `unknown` casts, `Record<string, any>`, `map[string]any`, untyped `dict`) where a narrow domain type fits.
   - Duplicate types for one data shape under different names (`UserResponse`, `UserData`, `IUser`).
   - Heavy class hierarchies where a union type or a plain struct or object suffices.
5. **Comment and docstring noise**
   - Narration comments that restate the next line (`// Increment counter by 1`, `// Return the user`).
   - Boilerplate docstrings on trivial internal functions whose signature and types tell the whole story.
   - Keep comments that explain *why*: a non-obvious workaround, an edge-case business rule, an external API quirk. List them in the report as kept.
6. **Idiomatic syntax and consistency**
   - Patterns that drift between agent sessions: `.then()` chains beside `async/await`, `for` loops beside `.map()/.filter()`, two error-wrapping styles in one package.
   - Verbose imperative loops that a standard-library call reads better as.
   - Generic names (`data`, `result`, `item`, `temp`, `handleProcess`) that should name the domain thing.

Tag each finding with its tier:
- **mechanical**: provably behavior-preserving and local: zero-reference dead code, commented-out code, debug prints, narration comments, a nil check the types make impossible, guard-clause flattening.
- **judgment**: changes shape or names: inlining an abstraction, narrowing or merging types, replacing a hierarchy, renames, syntax-consistency rewrites, removing a docstring on an exported symbol.

Done when every file in scope was read and each smell checked against it.

## 3. Report
Stop and present a concise report before changing any file:

- One line per finding: `<smell #> · <path>:<line> · <what> · <fix> · <tier>`, grouped by file or smell.
- The high-impact wins first: the biggest bloat cuts and the safest dead-code removals.
- The kept *why* comments.
- A recommended order: what to clean first.

Then get approval:
- **Saje is here:** ask which findings or modules she approves.
- **Unattended** (she's away, a lead or brief started the run, or the question sits unanswered): approve the mechanical tier yourself and record it under **Decisions I made**; the judgment tier goes under **Needs you** with your recommendation.

Done when the report exists and every finding is approved or set aside.

## 4. Clean up
Apply only the approved findings, under these guardrails:

1. **Work incrementally:** one logical module or feature at a time, never the whole repo in one pass.
2. **Keep public APIs:** exported signatures, CLI flags and API routes stay backward-compatible unless Saje says otherwise.
3. **Add no features:** a cleanup pass brings no new functionality, no new dependencies, and no "nice-to-have" error handling.
4. **Verify each module:** after each module, run the repo's checks that cover its files (tests, typecheck, lint). A red check reverts that module's cleanup; it never gets patched around.

Done when every approved finding is applied and its module's checks are green, or reverted with the reason. Report the net line count (`git diff --shortstat`) against the start: it should be negative.
