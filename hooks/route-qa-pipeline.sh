#!/usr/bin/env bash
# UserPromptSubmit hook — route any test-writing / automation request to the
# qa-pipeline skill FIRST (see root CLAUDE.md → "Writing / updating tests").
# Deterministic team-wide guard: the harness runs this regardless of model
# judgement, so a teammate's "напиши тесты" / "автоматизируй" / "add tests"
# always surfaces the routing reminder. Non-blocking: exit 0, stdout is added
# to the model's context.
prompt="$(cat | python3 -c 'import sys,json;print(json.load(sys.stdin).get("prompt",""))' 2>/dev/null)"
if printf '%s' "$prompt" | grep -qiE 'напиш.*тест|добав.*тест|дополн.*тест|обнов.*тест|покро.*тест|автоматизир|автотест|write.*test|add.*test|automate|cover.*(diff|test|тест)'; then
  echo "Team policy: the user is asking to write / add / automate tests. Invoke the qa-pipeline skill FIRST — it diffs the change and drives manual-qa / web-testing / api-testing. Do NOT jump straight into web-testing / api-testing unless the user handed over a ready test case."
fi
exit 0
