# PI summary

**PI summary**, in the project menu and in **More**, shows what the train has
delivered in a PI, for stakeholders:

- the rows are the products, which are the projects of the PI's
  PI-Features;
- the columns are the PI's iterations on a time axis, each as wide as its
  dates;
- a PI-Feature is shown once all its tasks are closed, in its project's row
  and in the iteration in which its last task was closed; a feature with an
  open task is shown only with **Show partly done features** (below);
- the releases (milestones, [Milestones](board.md#sec-milestones)) are markers at their dates in
  the row **Milestones**.

The page is read-only, shows only issues you may see, and links each feature
to its issue. It needs "View program board".

![PI summary page with the PI selector 2026-PI5, the Products menu, the unticked switch Show partly done features, iteration columns I1 to I5 with dates, the Milestones row with Gipfeli Go 1.4.1, 1.5.0, 1.5.1 and, at the end of I5, Gipfeli Go 2.0.0 reading to the left of its flag, and the empty product row Gipfeli Go.](img/summary.png)
/// caption
    attrs: {id: fig-summary}
The PI summary of 2026-PI5 at the start of the PI: the releases in the row Milestones, no PI-Feature done yet.
///

**Products and partly done features.** **Products** chooses the rows shown;
nothing ticked shows all. **Show partly done features** also shows each
PI-Feature with some but not all tasks closed, dashed and grey and with the
text "3 of 5 tasks done", in the iteration in which it is expected to be done:
the latest iteration of its open tasks.

- If no open task has an iteration, the feature stands in the last column,
  marked "not planned".
- If one is planned after the PI, it stands in the last column, marked
  "planned after this PI".
- If they are all planned before the PI, it stands in the first column.

Done features keep their place. Like the PI, both choices are part of the
page address, so a filtered view can be bookmarked or shared. The task counts
include tasks you may not see, as the rule for done features does. A feature
without tasks, or without any closed task, is never shown.

![PI summary with Products all and the ticked switch Show partly done features; the product row Gipfeli Go shows the done feature 4220 and dashed grey partly done features 4222, 1017 and 1018 with their task counts.](img/summary-filters.png)
/// caption
    attrs: {id: fig-summary-filters}
The PI summary with Show partly done features: dashed features with their progress, such as "1 of 2 tasks done" and "1 of 18 tasks done, planned after this PI".
///
