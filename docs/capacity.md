# Capacity, load and absences

## Capacity {#sec-capacity-table}

**More → Capacity** opens the capacity table of the selected PI: one row per person, grouped by team, and one column per
iteration.

- A capacity is the **net** number of days the person can work in the whole
  iteration: part-time work, vacation, public holidays and maintenance are
  already taken off. Short-term absences are taken off automatically
  ([Absences](#sec-absences)).
- Empty means "not set"; 0 means the person cannot work at all. Enter a 0 for
  people who are away for the whole iteration: then any work planned for them is
  flagged. Decimals can be typed with a point or a comma, at most two of them,
  and the zero before them can be left out (".5"); negative values are refused.
- A team's capacity in an iteration is the sum of its people, after
  absences.
- Below a value reduced by absences, the table shows "*n* d after
  absences".

Everyone who may view the board can read the table; "Manage capacity"
allows editing it.

![Capacity page with the PI selector, the CSV template link, the import form, the button Copy from 2026-PI4, and a table of people grouped by team with capacity inputs per iteration and notes such as 6.4 d after absences.](img/capacity-table.png)
/// caption
    attrs: {id: fig-capacity}
The capacity table of 2026-PI5 (part).
///

To fill the table quickly:

- **Fill row** next to a person puts the first value of the row into its
  empty fields;
- **Copy from** *previous PI* puts each person's capacity in the iteration
  with the same number of the previous PI into the empty fields.

Both only fill the form: values already entered are kept, and nothing is
saved before **Save**.

## Import capacities from a spreadsheet {#sec-capacity-import}

With "Manage capacity", the capacities of a PI can be imported from a CSV
file or an Excel workbook (.xlsx, first sheet) in the layout of the
following simple sheet:

| Redmine User | Capa IT 1 | Capa IT 2 | Capa IT 3 | Capa IT 4 | Capa IT 5 |
|:---|---:|---:|---:|---:|---:|
| shuber | 8 | 8 | 8 | 4 | 8 |
| Lea Brunner | 6 | 6 | 6 | 3 | 6,5 |

/// caption | <
    attrs: {id: tbl-capa-sheet}
Layout of a capacity sheet
///

- A person is found by login, or by name if exactly one person of the board
  has it.
- "Capa IT *n*" is the *n*-th iteration of the PI; columns without such an
  iteration are ignored.
- Decimal points and commas are accepted, also without the zero before them
  (".5"); values are rounded to two
  decimals, 0 is a value, and an empty cell never clears a capacity.

Steps:

1. **Download as template (CSV)** gives the current table in this layout.
2. Under **Import capacities from a spreadsheet**, choose the file and
   either **Only fill empty capacities** (default) or **Also overwrite set
   capacities**, then click **Import**.
3. The preview shows which iteration each column maps
   to, every value that would change with its old ("Now") and new
   ("Imported") value, and the warnings.
4. Click **Import** to save, or **Cancel**.
5. The capacity table opens with a summary: how many capacities were
   imported, each person with the values they got, the people who were
   already up to date, and the warnings again.

The import is best effort: it imports what it can and warns about the rest,
it never fails as a whole. The warnings are grouped:

| Group | When |
|:---|:---|
| File | The file cannot be read or is too large; it has no header row with "Redmine User" and "Capa IT n" in its first 10 rows; a column is in it twice (the first one is read). |
| Unknown people | No Redmine user has the login and no person of the board the name; the login is a Redmine user who is not a person of the board; a row has values but no login or name. |
| Invalid values | A value is no number of days of zero or more, or Redmine refuses it when saving (10,000 days or more). |
| Skipped | Several people of the board have the name; the person has no team (with the setting *Team of a person*; the reason is not given to who may not see that field); the person is in an earlier row already; the row has no values; set capacities kept because only empty ones are filled. |
| Missing from the file | People of the board without a row in the file; they keep their capacities. |

/// caption | <
    attrs: {id: tbl-capa-warnings}
Warnings of a capacity import
///

The import only writes capacities, never an issue.

![Preview page Import capacities of 2026-PI5 with the column mapping Capa IT 1 to 6, a table of ten values that change, and a yellow box with three warnings: Max Muster is unknown, the set capacities of Elena Steiner are kept, and five people of the board are not in the file.](img/capacity-import-preview.png)
/// caption
    attrs: {id: fig-capacity-import}
The preview of a capacity import: column mapping, values that change, and the warnings.
///

## Load {#sec-load}

The load of a cell is the sum of its tasks, in days:

- an unfinished task with a remaining estimate counts with its remaining
  estimate;
- every other task counts with its estimate;
- a task without estimate counts nothing and is reported as "unestimated".

Loads are shown per cell (team cell in the Teams view, person cell in the
People view) and per team line in the People view, each against the
capacity, for example "7.75 / 6.4 d". A load above the capacity is red. With a
capacity of 0 that is any work, also a task without an estimate. If a person has
work but no capacity is set, the load reads "4 / ? d" on orange, because nobody can
tell whether the work fits. The plan check lists both ([Plan check](plan-check.md)).
As long as nobody has a capacity in the PI, only the load is shown.

Card filters do not change loads. Expected spillovers
count in no load of the new PI. A task that may overlap counts in the
iteration it is planned in. Loads follow every change of a task, a capacity
or an absence.

## Absences {#sec-absences}

An absence is an ordinary Redmine issue of an absence tracker, in any
project: its assignee is away from the start date to the due date, both
included. Absences are meant for short-term, unplanned time away such as
sickness. Planned time off such as vacation is already part of the net
capacity; entering it as an absence would count it twice.

**Effect.** An absence reduces the person's capacity in every iteration it
overlaps, in proportion to the working days it removes: 3 absent days in an
iteration of 10 working days leave 70 % of the capacity. Redmine's
non-working days (Administration → Settings → Issue tracking) are never
absent days. An iteration without a start date cannot be reduced. An absence
without a start or due date counts nowhere; the plan check and the capacity
table list it. Only absences you may see in Redmine are shown and counted.

**On the board.** In the People view an absence is a striped bar on the lane
of its assignee, at its dates within the iteration columns; an absence over two iterations has a bar in each.
Absences are never cards and never count as load.

![The lane of Jonas Widmer with a striped purple bar at the top of two cells spanning 3 to 8 December, and the cell header 7.75 / 6.4 d in red.](img/absence-bar.png)
/// caption
    attrs: {id: fig-absence-bar}
Absence bars of Jonas Widmer at the top of his cells in 2026-PI5-I2 and I3; the capacity of the cell reads 6.4 d instead of 8 d.
///

**Add or change an absence.** With "Edit program board" and Redmine's
permission to add issues in the absence project:

1. Click **Add absence** under a person's name. The dialog "Absence of
   *name*" opens.
2. Enter **Start date** and **Due date**, then **Save**. The board creates
   an issue "Absence: *name*" in the absence project, as you.

Clicking a bar opens the same dialog for that absence, for whoever may edit that issue in Redmine: change
the dates and **Save**, or follow **Open in Redmine**. Absences are deleted
in Redmine itself.

<div class="grid" markdown>

<div markdown>

![Dialog Absence of Elena Steiner with empty Start date and Due date fields and the buttons Save and Close.](img/add-absence-dialog.png)
/// caption
    attrs: {id: fig-add-absence}
Adding an absence.
///

</div>
<div markdown>

![Dialog Absence of Jonas Widmer with start date 12/03/2026, due date 12/08/2026, Save, Close and the link Open in Redmine.](img/absence-dialog.png)
/// caption
    attrs: {id: fig-absence-dialog}
Changing an absence.
///

</div>

</div>

## Public holidays {#sec-holidays}

When the administrator has switched on *Use public holidays*
([Public holidays](administration.md#sec-settings-holidays)), each iteration column lists its holidays under its
dates (see the header of 2026-PI5-I4 in the [board figure](index.md#fig-board-people)). The forecast
skips them like Redmine's non-working days, so a capacity is spread over the
days left. A holiday never reduces a capacity, which is entered net of
holidays already, and is never an absent day.
