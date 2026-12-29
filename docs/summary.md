# PI summary

**PI summary**, in the project menu and in **More**, shows what the train has
planned and completed in a PI, for stakeholders:

- the rows are the products, which are the projects of the PI's
  PI-Features;
- the columns are the PI's iterations on a time axis, each as wide as its
  dates;
- a completed PI-Feature is in the iteration in which its last task was
  closed, a planned one in the iteration in which its last open task is
  planned;
- the releases (milestones, [Milestones](board.md#sec-milestones)) are at their dates in the row
  **Milestones**: ⚑ and "achieved" when the version is closed, ⚐ and
  "planned" until then.

The page is read-only, shows only issues you may see, and links each feature
to its issue and each release to its version. It needs "View program board".

![PI summary of 2026-PI5 with the PI selector, the Products menu and the iteration columns I1 to I5 with their dates. The Milestones row has two achieved releases with a filled flag and two planned ones with an outlined flag. In the rows of three products, completed PI-Features have a solid green edge and planned ones a dashed grey edge, each with the word below its name; a last column, Not in these iterations, has two planned ones.](img/summary.png)
/// caption
    attrs: {id: fig-summary}
The PI summary: completed and planned PI-Features of three products, and the releases of the PI.
///

**Planned or completed.** The administrator can choose which statuses of a
PI-Feature mean planned and which completed
([PI summary](administration.md#sec-settings-summary)). Then only PI-Features with one of these
statuses are shown, and a line below the table says how many others there are
and in which statuses. Without that choice all are shown: as completed when
the PI-Feature or all its tasks are closed, otherwise as planned.

A completed PI-Feature has a solid green edge and says "Completed", a planned
one a dashed grey edge and "Planned" with its progress, such as "3 of 5 tasks
done". If the status of a PI-Feature and its tasks disagree, the status counts
and the text tells you: "Completed, 3 of 5 tasks done".

**Not in these iterations.** A PI-Feature that belongs to the PI but to none
of its iterations is in a column of its own at the end, with the reason. The
column is there only when it is needed.

| Text | Reason |
|:---|:---|
| no tasks | Nobody has broken the PI-Feature down yet. |
| 4 tasks without an iteration | None of its open tasks is planned. The text is also at a PI-Feature in an iteration if only some of its tasks are planned. |
| last task in 2027-PI1-I1 | Its last open task is planned in another PI. |
| last task done on 01/08/2027 | It was completed before or after the PI. |
| closed on 01/08/2027 | It was closed before or after the PI, without a closed task. |

/// caption | <
    attrs: {id: tbl-summary-outside}
Why a PI-Feature is in none of the iterations
///

A day between two iterations, such as a weekend, counts for the iteration that
ended last. The number of tasks and the iteration of a PI-Feature include tasks
you may not see.

**Products** chooses the rows shown; nothing ticked shows all. Like the PI, the
choice is part of the page address, so a filtered view can be bookmarked or
shared. The releases are always those of all products.

![PI summary with the open menu Products, in which one of three products is ticked, and the button Apply; the table has the row of this product only and still all four releases.](img/summary-filters.png)
/// caption
    attrs: {id: fig-summary-filters}
The PI summary narrowed to one product.
///
