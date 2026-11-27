@AGENTS.md

## Claude Code

- After every Edit or Write, a hook (`.claude/hooks/lint.rb`) runs
  `rubocop -a` on a changed Ruby file and `eslint --fix` on a changed
  JavaScript file, then shows you what it could not fix. Fix those offenses
  before moving on. The hook may have changed the file, so read it again
  before the next edit.
- `.claude/settings.json` holds the shared permissions; personal ones go into
  `.claude/settings.local.json`, which is not committed.
