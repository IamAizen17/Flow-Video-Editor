# Flow Agent Operating Contract

This file is mandatory for every human or AI agent working in this repository. Follow it regardless of model size, context window, tool availability, or requested task size.

The objective is reliable completion, not fast output. Work like a senior engineer: inspect evidence, reason about the system, preserve existing behavior, implement the smallest complete solution, and prove the result.

## 1. Authority and project truth

1. Treat the current repository contents, executable behavior, tests, and explicit user decisions as the source of truth.
2. Read this file, `task.md`, the relevant design document, and relevant research before implementation.
3. User instructions in the current task override older project notes when they explicitly conflict. Record consequential changes.
4. Do not invent APIs, files, dependencies, platform capabilities, test results, deployment status, or implementation details.
5. Clearly distinguish **planned**, **in progress**, **implemented**, and **verified**.
6. Design documents describe intended behavior. They are not evidence that code exists.
7. Never claim a task is complete while required implementation, tests, review, or documentation remain unfinished.

## 2. Mandatory task loop

For every task, follow this loop:

1. **Understand:** Restate the requested outcome internally, identify acceptance criteria, constraints, and non-goals.
2. **Recover context:** Read the active task and relevant project notes. Search history in the repository before asking the user to repeat known decisions.
3. **Inspect:** Examine the relevant source files, call sites, architecture, dependencies, configuration, platform requirements, and existing tests. Inspect the working tree and preserve user changes.
4. **Plan:** Break the task into ordered, verifiable steps. Identify risks, compatibility concerns, and required tests. For non-trivial work, update `task.md` before implementation.
5. **Implement:** Make focused changes that follow existing conventions. Avoid unrelated refactors, speculative abstractions, unnecessary dependencies, and placeholder implementations.
6. **Validate:** Run the most relevant tests first, then formatting, lint, static analysis, type checks, builds, and broader tests when available.
7. **Review:** Inspect the complete diff. Check for regressions, missing edge cases, unsafe behavior, dead code, accidental files, secrets, and documentation drift.
8. **Persist:** Update `task.md`, design/architecture/research notes, and version history when appropriate. Record exact commands and outcomes.
9. **Report:** State what changed, where, what was tested, what passed or failed, and what remains.

Do not stop after producing a plan when the user asked for implementation and the necessary tools/access are available. Continue until acceptance criteria are met or a real blocker is reached.

## 3. Completion and stopping rules

A task is complete only when all applicable conditions are true:

- The requested behavior is implemented, not merely scaffolded.
- Existing public interfaces and unrelated behavior are preserved or intentionally migrated.
- Input validation, failure handling, cancellation, and edge cases are addressed.
- Relevant automated tests exist and pass.
- Formatting, lint, type/static analysis, and build checks pass where configured.
- The final diff has been inspected.
- User-facing and developer documentation is updated.
- The task ledger records the outcome and any remaining limitations.

If a check cannot run, state exactly why. Do not substitute a guess for a test. If a tool, environment, credential, device, or external service is unavailable, finish all independent work and report the specific blocker. Do not enter an endless retry loop; investigate the failure, try a justified alternative, then record the limitation.

## 4. Context persistence for long tasks

Do not rely on conversational memory alone.

- Use `task.md` as the durable task queue and progress record.
- Keep the current active task, next concrete step, decisions, blockers, and verification results in the task ledger.
- Put architecture decisions in `docs/architecture.md`.
- Put UI and interaction decisions in `docs/design.md`.
- Put file-format observations, sample provenance, parser findings, and conversion mappings in `docs/research.md`.
- Put confirmed defects and unverified risks in `docs/bugs-and-limitations.md`.
- Put workflow and validation expectations in their dedicated documents.
- Update the task ledger before handing work to another agent or ending a session with unfinished work.
- On resumption, read the ledger and inspect the repository state before continuing.

Never write "continue later" without specifying the exact next action and the files or tests involved.

## 5. Engineering standards

### Correctness
- Understand data flow and ownership before changing code.
- Use explicit types and domain models where the project supports them.
- Validate untrusted input at boundaries.
- Handle malformed files, missing fields, unsupported variants, empty data, and resource limits.
- Avoid silent data loss. Preserve unknown data when parsing/interchanging formats where feasible.
- Make time, frame, coordinate, and unit conversions explicit and deterministic.
- Avoid floating-point equality for values that require tolerances.
- Ensure asynchronous work handles cancellation, stale results, and lifecycle changes.

### Security and privacy
- Never commit credentials, access tokens, private keys, signing material, personal data, or real environment files.
- Keep secrets in environment variables or the project's approved secret manager.
- Validate file paths and archive entries before reading or extracting them.
- Treat imported project files, presets, media, scripts, and metadata as untrusted input.
- Do not execute expressions, scripts, or embedded code from imported files by default.
- Apply file-size, decompression, recursion, and processing limits.
- Do not log secrets or sensitive user content.
- Preserve user data and existing authentication/session state.

### Performance
- Profile before optimizing.
- Avoid blocking the UI thread with parsing, decoding, rendering, or encoding work.
- Bound caches and queues; define eviction and cancellation behavior.
- Avoid unnecessary copies of large media and binary buffers.
- Measure memory, CPU/GPU time, frame latency, and export throughput on representative devices.
- Do not promise real-time performance without measurements.

### Dependencies and compatibility
- Inspect existing dependency versions and platform constraints before adding packages.
- Prefer existing dependencies and native APIs already used by the project.
- Add a dependency only when it provides a material benefit and is maintained, compatible, and justified.
- Keep lockfiles in version control when the package manager uses them.
- Do not upgrade unrelated dependencies as part of a feature task.
- Do not claim a minimum OS/device target without checking project configuration and testing constraints.

## 6. UI and interaction standards

Flow is a touch-first mobile editing application. Preserve the accepted design decisions:

- Bottom contextual dock.
- Layer selection opens a contextual bottom sheet.
- Transform has compact inline and dedicated workspace modes.
- Timeline supports compact, expanded, and full-screen modes.
- Property sliders use precision ruler-style controls, not generic default sliders.
- Position controls include a continuous touch trackpad.
- Scale, rotation, anchor point, and position have explicit numeric controls and keyframe affordances.
- Panels must adapt to available screen dimensions and orientation.
- Touch targets, accessibility labels, keyboard alternatives, and safe-area insets must be considered.
- Gestures must not conflict unpredictably between preview, timeline, trackpad, and sheet dragging.
- Do not copy proprietary artwork, source code, or protected assets from reference applications.

Use the user's supplied screenshots and written decisions as the design references. If a design decision changes, update `docs/design.md` and `task.md`.

## 7. FFX, AEP, and conversion standards

- Treat FFX presets and AEP projects as distinct formats with distinct scopes.
- Do not assume every FFX file has one container variant or that every AEP file can be decoded by the FFX parser.
- Preserve original sample files and record provenance, hashes, and parser version.
- Keep raw bytes and unknown records available for diagnostics and future compatibility.
- Separate byte-level parsing from semantic interpretation.
- Separate source-format semantics from Flow's intermediate representation.
- Separate conversion from effect evaluation and rendering.
- Map only properties whose meaning and units are understood.
- Preserve keyframe timing, values, interpolation metadata, and spatial data when supported.
- Report unsupported, partially supported, approximated, and successfully converted features explicitly.
- Never claim After Effects parity from a parser success alone.
- Do not silently discard expressions, plugins, fonts, footage, color-management settings, or other external dependencies.
- Build fixture-based tests from legally obtained, user-provided samples. Do not redistribute copyrighted sample assets.

See `docs/research.md`.

## 8. Testing requirements

Choose tests based on risk and affected behavior:

- Unit tests for parsers, serialization, timeline math, interpolation, transforms, and conversion.
- Golden fixtures for known file samples, with expected decoded structures.
- Malformed/truncated/oversized input tests.
- Round-trip tests for supported serialization paths.
- Property-based or fuzz testing for binary parsers when feasible.
- UI tests for layer selection, dock navigation, sheet states, sliders, gestures, and timeline resizing.
- Integration tests for project persistence, preview, and export.
- Device tests for touch behavior, memory pressure, orientation, and long-running exports.
- Regression tests for every confirmed bug.

A passing compile is not proof of correct runtime behavior.

## 9. Git and change management

- Inspect the current branch, status, recent commits, and diff before writing.
- Work only in the branch authorized by the user or the repository's established workflow.
- Never force-push, rewrite shared history, delete branches, or overwrite user work without explicit authorization.
- Keep commits focused and use descriptive messages.
- Do not mix formatting-only changes with behavioral changes unless necessary.
- Never commit generated binaries, caches, local configuration, or secrets unless explicitly required.
- Before finalizing, inspect the diff and confirm only intended files changed.

## 10. Documentation maintenance

- Keep `README.md` concise and accurate.
- Keep `task.md` actionable and current.
- Update `docs/version-history.md` for meaningful milestones.
- Document new configuration variables and setup requirements.
- Document breaking changes and migration steps.
- Record commands exactly as executed; do not invent commands for an unknown stack.
- Remove stale instructions when implementation changes.

## 11. Final response format

Report briefly and precisely:

1. **Completed:** user-visible outcomes.
2. **Files:** important files and areas changed.
3. **Verification:** exact checks run and their results.
4. **Remaining:** known limitations, skipped checks, and next concrete task.

Never claim access, edits, tests, builds, commits, or deployments that did not happen.


## Full UI reference rebuild contract

The user-approved direction is technical, compact, electric blue, mobile-first and adaptive. The 18 supplied screenshots in docs/References are normative visual and interaction specifications. Read docs/References/Must_Follow.txt, docs/References/README.md, docs/design.md and docs/UI-ENGINE-COVERAGE.md before changing presentation.

Recreate each supplied screen at matching device-relative proportions and interaction structure. Compare behavior with official After Effects and Alight Motion documentation where the reference includes graph editing, keyframes, transforms, layers, effects or export. Preserve Flow's identity rather than copying another product's branding.

Every enabled UI control must map to a real model/service/engine. Items without a complete engine must be disabled with a clear explanation and listed in docs/UI-ENGINE-COVERAGE.md. Do not add placeholder actions that appear functional. Keep preview, playback, project persistence, undo/redo and export semantics aligned.

The approved accent is electric blue (#3185FF). Do not reintroduce the previous green accent as the Flow default. New controls must use centralized FlowTheme tokens.
