# Architecture Guidelines

Coding and architectural principles for Companion. Focused on clarity, testability, and adherence to established conventions.

## 1. UI

- **Modern UI:** Prefer SwiftUI over AppKit. Use AppKit only for capabilities SwiftUI cannot provide on macOS 26 (Dock tile rendering, borderless click-through overlay windows).
- **Clarity:** Split long bodies in SwiftUI views into named subviews. A `body` longer than ~30 lines is a smell.
- **Separation of concerns:** Do not put business logic directly in views. ViewModels own state and side effects; views render.
- **Styling:** Use asset-catalog colors and SF Symbols (or the bundled pet art). Do not hardcode hex values in views.

## 2. Code organization & style

- **Organization:** Single macOS target — organize by feature folder (`Pet/`, `Behaviors/`, `DockTile/`, `Roaming/`, `Agents/`, `App/`, `UI/`). Use the CONTEXT.md glossary terms for type names.
- **Modularity:** Keep files concise (under ~500 lines) and split distinct types into separate files.
- **Safety:** **Never use force unwrapping (`!`)** — this applies in tests too. See §4 for safe alternatives. Force-cast (`as!`) and `try!` are equally banned.
- **Code quality:** Use the latest Swift syntax. Keep types immutable when possible. Don't introduce new build warnings or duplicated code.
- **Feature check:** Before adding a new feature, search the codebase to see if it already exists. Reuse beats reinvent.

## 3. Architecture & testability

### 3.1 Asynchronicity
- Prefer `async`/`await` over completion handlers for new code.
- Don't migrate working completion-handler APIs unless the task asks for it (surgical changes rule).

### 3.2 Dependency injection
- Constructor injection over singletons. If a type takes a database/network/clock dependency, pass it in.
- Singletons are acceptable only for stateless utilities. Anything with mutable state must be injectable for tests.

### 3.3 Testable seams
- Wrap third-party APIs (Dock tile, Accessibility) behind a thin protocol so tests can substitute.
- Date/time access goes through an injectable `Clock` or equivalent, not `Date()` — the behavior state machine especially must be testable with a controlled clock.

## 4. Testing

- **Framework:** Prefer **Swift Testing** over XCTest for new tests. Existing XCTest stays — don't migrate as a side effect.
- **UI testing:** Keep view logic out of the views (§1) and test it directly. Rendering itself is not covered by tests — check it by running the app.
- **Setup:** Use helper factories and shared fixtures. Don't duplicate setup across test files.
- **Concurrency:** Mark suites with `@MainActor @Suite(.serialized)` if they touch shared state.
- **Safe unwrapping in tests:** Make helpers `throws` so callers use `try` instead of `try!`. Use `#require` (Swift Testing) or `XCTUnwrap` (XCTest) to unwrap optionals — they fail with a clear message instead of crashing.

```swift
// ❌ WRONG
let data = try! JSONEncoder().encode(value)
let dict = result as! [String: Any]

// ✅ CORRECT — helpers throw, #require unwraps optionals
private func makeDict(from value: some Encodable) throws -> [String: Any] {
    let data = try JSONEncoder().encode(value)
    let raw = try JSONSerialization.jsonObject(with: data)
    return try #require(raw as? [String: Any])
}
```

- **Never weaken an assertion to make a test pass.** If a test fails, fix the code or fix the test's premise — don't relax the check. If you must change an assertion, explain why in the commit message.

## 5. Documentation & comments

- **Intent over restatement.** Focus comments on **why**, not what. Well-named identifiers explain what.
- **What to document with `///`:**
  - Type-level: Document public classes/structs/enums with their purpose.
  - Public API: Document parameters, return values, side effects, and constraints.
- **What to document with `//`:**
  - Non-obvious algorithms, parsers (with concrete examples), performance considerations, threading implications, workarounds for specific bugs.
- **What to avoid:**
  - Line-by-line narration of obvious code.
  - Comments that restate the code (`// increment counter` above `counter += 1`).
  - Comments referencing the current task or PR ("added for X flow", "fixes issue #123") — those belong in commit messages.

## 6. Concurrency & state management

- **Main thread:** Use `@MainActor` on ViewModels and UI-related classes.
- **Async dispatch:** Use `Task {}` instead of `DispatchQueue.main.async`. Consider making the containing method `async` instead of spawning a Task.
- **`nonisolated` vs `nonisolated(nonsending)`:**
  - `nonisolated` async functions run on an arbitrary background thread.
  - `nonisolated(nonsending)` async functions run on the caller's actor — every internal `await` resume point also returns to that actor.
  - **Prefer `nonisolated(nonsending)`** unless you specifically need to leave the caller's context.
- **Task isolation inheritance:** `Task { }` inherits the static isolation of where it's declared.
  - Inside `@MainActor` context → Task runs on MainActor (no extra annotation needed).
  - Inside non-isolated context → Task runs on the global executor.
  - Use `Task { @MainActor in }` to jump TO MainActor from non-isolated context.
  - **Avoid `await MainActor.run { }`** — use `Task { @MainActor in }` instead. Declaring isolation upfront is clearer.
- **Sendable:** Ensure value types crossing concurrency boundaries are `Sendable`.

## 7. Useful patterns

- **Logging:** Use `os.Logger` with `%@` as the format string; pass interpolated strings as a separate argument so they don't appear in production logs.
- **Dates:** For "conceptual" dates (calendar day in the user's timezone), use a wall-clock-date type. Use `Date` only for instant-in-time semantics.

---

## Appendix: Working with this repository

When implementing a new feature:

1. **Read this document.** Read also the @AGENTS.md "Working principles" section.
2. **Search before writing.** Use `Grep` to confirm the API/utility/component doesn't already exist.
3. **Plan with verifiable checks.** Write the success criterion first (see AGENTS.md §2).
4. **Stay surgical.** Every diff line must trace back to the task.
5. **Run tests.** Don't trust a green compile.
6. **Self-review the diff** (e.g., with `/simplify`) before opening a PR.
