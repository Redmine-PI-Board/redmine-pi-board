# Acceptance criteria

The plugin was built from user stories, each with numbered acceptance
criteria. The files of this folder list every story and every criterion, one
file per epic, with the tests that prove it:

```yaml
PB-301:
  story: "Create a task in a board cell"
  criteria:
    2:
      text: >-
        Team and iteration are prefilled from the cell and can be changed.
      tests:
        - system/board_task_system_test.rb#test_a_task_is_created_in_the_cell_it_was_started_from
```

- `tests` names test methods as `<file below test/>#<method>`. Together they
  fail when the criterion no longer holds. A test may prove several criteria.
- `elsewhere` stands in place of `tests` for the few criteria that no test of
  this repository can prove, and says where they are checked instead, for
  example by a job of the pipeline.
- `changed_by` names the later story or decision that changed a criterion on
  purpose and says what holds instead. Its `tests` prove what holds now.
- `gap` says where the plugin does not do what the criterion says although
  nothing changed the criterion. Its `tests` prove the part that is built. A
  gap stays until the plugin or the criterion changes;
  `grep -rn -A3 'gap:' test/acceptance` lists them all.
- `not_built` marks a story that was not built, with the reason.
- `requirements.yml` lists the customer's requirements with the scenario
  tests of `test/system/scenarios`, which walk through each of them in the
  browser as its user would.

`test/unit/pi_board_acceptance_test.rb` keeps the files honest: it fails when
a criterion names neither a test nor a gap, names a test that does not
exist, or when no requirement or criterion names a scenario test.

When behaviour changes on purpose, change the criterion's text and its tests
in the same commit. When a test is renamed, rename it here too.
