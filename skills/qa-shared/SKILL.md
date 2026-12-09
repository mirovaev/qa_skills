---
name: qa-shared
description: Reference files shared by the qa-pipeline skills (runner adapters for test runners, file-discovery rules, where expected results come from). Not invoked directly — qa-pipeline, web-testing, api-testing, autotest-review, coverage-matrix, project-analyzer and generate-docs read files from this folder.
---

# qa-shared — shared reference for qa-pipeline

This skill has no workflow of its own. It ships files that the other skills of the
qa-pipeline set read by relative path (`../qa-shared/...` from their own folder):

- `file-discovery.md` — how to find and read project files before writing test cases / autotests.
- `expectations.md` — where a test case's expected result comes from (confirmed product rules →
  project requirements → code), what counts as suspicious behaviour, and the `product-rules.md` format.
- `runner-adapters/<adapter>.md` — stack-specific syntax for a test runner. The adapter name
  comes from `{profile.runner_adapter}` set by `project-analyzer`.

Adding a new test runner = adding a file to `runner-adapters/` plus a row in the
`project-analyzer` tables. Adapters describe a technology, never a specific project.
