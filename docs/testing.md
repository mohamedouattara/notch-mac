# Tests and evaluation

[← Back to the README](../README.md)

This guide explains how Notch is checked: fast checks without any model, end-to-end tests on the real app, and a benchmark of the chat modes.

## Contents

1. [Which checks run without calling a model?](#1-which-checks-run-without-calling-a-model)
2. [How do the end-to-end tests work?](#2-how-do-the-end-to-end-tests-work)
3. [How are the chat modes evaluated?](#3-how-are-the-chat-modes-evaluated)
4. [Quiz](#quiz)

---

## 1. Which checks run without calling a model?

| Check | Command |
|---|---|
| Runtime checks (usage parsing, terminal sessions, activities) | `bash tools/check-runtime.sh` |
| Shell and Python syntax, localization, secrets | Run by CI on every push and pull request |
| Build (Release, unsigned) | CI, or `./install.sh` locally |

> [!WARNING]
> A duplicate key in the French table crashes Notch at launch. CI blocks it.

**In summary:** fast checks, no subscription used, on every pull request.

---

## 2. How do the end-to-end tests work?

`tools/e2e/run_e2e.py` drives the running app through the bus, as a user would: it sends messages, reads the chat state and checks the result. Claude runs on Haiku to keep the cost low.

```bash
python3 tools/e2e/run_e2e.py                          # every test
python3 tools/e2e/run_e2e.py test_assistant_autonomy  # one test
```

- Test conversations are **ephemeral** and the settings a test changes are restored.
- Usage limits, clocks and resets are simulated with test-only settings (`e2eUsage.<agent>`, `e2eUsageClock`, `e2eResetSeconds`…), so the handoff can be tested without reaching a real limit.
- Each run writes a report in `tools/e2e/results/`, which stays on your Mac (not published).

> [!NOTE]
> These tests use your Claude and ChatGPT subscriptions. Run the ones that cover your change.

**In summary:** the real app, the real CLIs, driven through the bus.

---

## 3. How are the chat modes evaluated?

The benchmark uses the running app and both local CLIs. Python and SQLite compute the answer keys. The initial standard suite (seed 42) scored **25/25** in each mode, including both standalone agents. The harder suite adds rounding at multiple stages, business dates across a leap day, Python iterator aliasing and SQL with `NULL` and window functions.

The first hard run completed three of 20 questions before a provider reached its usage limit. All four modes answered those three correctly. The sample is too small to estimate the benefit of debate. Run reports stay on your Mac (`eval/results/`, not published).

```bash
python3 eval/run_eval.py --suite hard --seed 42 --per-family 5
python3 eval/run_eval.py --resume eval/results/<your-run>.json
```

---

## Quiz

Check what you remember. Click a question to see the answer.

**1. Which command runs the checks that call no model?**

<details>
<summary>Answer</summary>

`bash tools/check-runtime.sh` (CI runs the others).

</details>

**2. How do the end-to-end tests test a usage limit without reaching it?**

<details>
<summary>Answer</summary>

With test-only settings such as `e2eUsage.<agent>` and `e2eResetSeconds`, which simulate the usage share and the reset.

</details>
