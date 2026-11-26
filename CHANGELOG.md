## [2.0.0] - 2026-11-26

### 🚀 Features

- *(pb-214)* Show the tags of an issue on its card
- *(pb-609)* Draw the dependency lines from the dependent task to its predecessor
- *(pb-609)* Draw the dependency lines from the dependent task and colour them by level
- *(pb-213)* Keep the headers of a large board in view and let it get denser
- *(pb-207)* Show the releases of the versions as milestones above the teams
- *(pb-205)* Filter the cards by status and search them
- *(pb-203)* Color every card by its PI-Feature
- *(pb-405)* Dim the cards outside the selected PI-Feature
- *(pb-308)* Enter the task of a breakdown in separate fields
- *(pb-307)* Assign the tasks of a breakdown from the dialog
- *(pb-402)* Add, create and remove the features of a PI
- *(pb-301)* Create a task in a cell of the board
- *(pb-303)* Edit a task in a side panel of its card
- *(pb-803)* List the pi-features without tasks in the plan check
- *(pb-608)* Grade every dependency as red, orange or blue
- *(pb-608)* Show the levels on the cards, the lines and in the plan check
- *(pb-210)* Show a summary board of the done pi-features by product and iteration
- *(pb-907)* Add a websocket server for live updates and its setting
- *(pb-907)* Refresh the open boards when an issue or a relation changes
- *(pb-1003)* Seed boards of realistic size for the load test
- *(pb-508)* Read the rows of a csv file or an excel workbook
- *(pb-508)* Import the capacities of a pi from a spreadsheet with a preview
- *(pb-703)* Carry a spillover over as a follow-up task
- *(pb-908)* Draw the board in the browser from its data
- *(pb-908)* Turn on yjit with an administrator setting
- *(pb-909)* Log which issues changed for the boards
- *(pb-909)* Update the board by changes only
- *(pb-216)* Keep the row names in view and collapse a team
- *(pb-216)* Show the number of cards under the row name
- *(pb-215)* Draw a card in two lines and show only what is there
- *(pb-217)* Show the first cards of a cell and a link for the rest
- *(pb-218)* One toolbar with filter menus and a level choice
- *(pb-218)* Add focus mode, the findings button and the more menu
- *(pb-219)* Add the overview level with a square per card
- *(pb-220)* Add the side panel with the features and the plan check
- *(pb-220)* Group the findings of the plan check by person and iteration
- *(pb-220)* Move the pi backlog into the unplanned tab
- *(pb-220)* Show the card in a task tab instead of a dialog
- *(pb-221)* Search while typing with a count and a jump to the matches
- *(pb-610)* Choose which dependency lines to draw and string the cells in the overview
- *(pb-222)* Let the left edge of a card mean the feature and show the state as a tint and a symbol
- *(pb-223)* Make card text larger, darker and the buttons on a card 24 px
- *(pb-224)* Show the extra tags of a card in a tooltip
- *(pb-406)* Move remove from pi into a menu on the feature
- *(pb-507)* Know the public holidays from the plugin settings
- *(pb-507)* Skip public holidays in the forecast
- *(pb-507)* Show public holidays in the iteration columns

### 🐛 Bug Fixes

- *(pb-214)* Show no tags when additional tags has issue tags switched off
- *(pb-207)* Also take milestones from versions shared with the board's project
- *(pb-205)* Match a searched issue number exactly
- *(pb-303)* Refuse estimates that are no number and keep the current person
- *(pb-307)* Keep the person, team and iteration of a task when one list changes
- *(pb-308)* Define the labels and messages of the breakdown form
- *(pb-907)* Keep the cached board apart for users who see other issues
- *(pb-908)* Refresh the cached data when a role's permissions change
- *(iaedp-159)* Search the candidates of a dependency in the database
- *(iaedp-159)* Narrow the feature list of add task also in safari
- *(iaedp-159)* Let an open breakdown follow the board's refresh
- *(iaedp-160)* Show the relation to a follow-up in both histories
- *(iaedp-160)* End live updates when the session ends
- *(iaedp-160)* Never fail a board page over the pre-render's list
- *(iaedp-161)* Give every board action a message that fits it
- *(iaedp-164)* Save a person or an iteration chosen in the breakdown
- *(iaedp-167)* Warn on both cards of a red dependency the forecast flags
- *(iaedp-168)* Refuse unreadable capacity files with a message
- *(iaedp-169)* Refuse a follow-up when the workflow forbids the close status
- *(iaedp-170)* Write whole days into an integer feature estimate field
- *(pb-213)* Make the arrow the row button and add collapse all
- *(pb-213)* Fix the click handler and the lint errors in the row layout
- *(pb-217)* Add the texts of the cell link
- *(pb-219)* Keep the percent of a load a plain division
- *(pb-215)* Wrap a long subject onto a second line
- *(pb-215)* Say only what is set on the second line of a card
- *(pb-217)* Count the hidden cards in translatable texts
- *(pb-218)* Apply the filter menus with a button
- *(pb-218)* Fit the board again when the toolbar or a message changes
- *(pb-218)* Finish the toolbar menus and the message box
- *(pb-217)* Count the cards of every cell and row and offer "show all"
- *(pb-219)* Draw the overview with 8 px squares in every card state
- *(pb-220)* Start the side panel closed on small windows
- *(pb-220)* Count the features and fold and narrow the plan check
- *(pb-220)* List features with nothing unplanned only on request
- *(pb-220)* Open the task tab at once and close it with escape
- *(pb-220)* Keep the task open after a save and end the selection on close
- *(pb-221)* Put the search count in one translatable text
- *(pb-221)* Step through the matches with buttons and open hidden findings
- *(pb-610)* End the line of a card behind "+ n more" at that link
- *(pb-218)* Keep the board's choices per project
- *(pb-610)* Select a cell in the overview and count lines at "+ n more"
- *(pb-222)* Give a card without a feature a dotted edge
- *(pb-608)* Keep a line within the last column inside the board
- *(pb-215)* Keep a one-line card at 42 px with the dependencies in line 2
- *(pb-217)* Keep an empty cell low
- *(pb-219)* Fit the overview of 2,250 cards on about one screen
- *(pb-220)* Put the panel button in the toolbar and keep features on one line
- *(pb-601)* Answer a dependency change in the task tab

### 📚 Documentation

- *(pb-501)* Describe capacities as net of planned time off
- *(pb-214)* Describe the tags on the cards
- *(pb-609)* Describe the direction and the levels of the dependency lines
- *(pb-213)* Describe the layout of a large board
- *(pb-213)* Keep the large board paragraph apart from the next one
- *(pb-207)* Describe the milestones and their settings
- *(pb-207)* Keep the milestones paragraph apart from the next one
- *(pb-205)* Describe the card filters and the search
- *(pb-203)* Document the colors of the cards
- *(pb-405)* Document the dimming of the cards
- *(pb-308)* Describe the breakdown form
- *(pb-307)* Describe the assignment in the breakdown dialog
- *(pb-402)* Describe adding, creating and removing features of a PI
- *(pb-301)* Describe the creating of a task in a cell
- *(pb-303)* Describe the side panel of a card
- *(pb-303)* Put the side panel paragraph before the dependencies
- *(pb-803)* Describe the pi-features without tasks in the plan check
- *(pb-902)* Describe redmine as the only plan
- *(pb-608)* Describe the three levels of dependency warnings
- *(pb-210)* Describe the pi summary
- *(pb-907)* Describe live updates and what the servers must allow
- *(pb-907)* Describe how the board stays fast with many open boards
- *(pb-1003)* Record the board's size and speed
- *(pb-508)* Describe importing the capacities
- *(pb-703)* Describe carrying over as a follow-up task
- *(pb-908)* Describe the board drawn in the browser and yjit
- *(pb-909)* Describe the updates by changes
- *(iaedp-158)* Describe the style checks
- *(iaedp-163)* Describe where the board's controllers are
- *(iaedp-165)* Say where the board's state is
- *(pb-213)* Describe collapse all and the per-project memory
- *(pb-507)* Describe public holidays

### ⚡ Performance

- *(pb-203)* Build the feature colors only once per board refresh
- *(pb-907)* Read the board's custom field values without building redmine's field lists
- *(pb-907)* Render the board once per change for all open boards
- *(pb-908)* Render the data of the open boards ahead after a change
- *(pb-908)* Skip drawing the cards of cells out of view
- *(pb-908)* Keep the board's data compressed in the cache
- *(pb-908)* Compute the board's stamp from aggregates
- *(pb-908)* Send the urls of the cards as patterns
- *(pb-908)* Look up what every card needs once
- *(pb-908)* Reuse the pi-features and the working days within a render
- *(iaedp-160)* Look up the boards of a change once

### 🚜 Refactor

- *(pb-609)* Remove the flagged line style that the levels replaced
- *(pb-303)* Move the comment of the breakdown action back to it
- *(pb-308)* Write the issue link of a breakdown task plainly
- *(pb-210)* Let other pages read the pi-features of a pi
- *(pb-909)* Build the feature panel and the plan check from items
- *(iaedp-158)* Follow redmine's rubocop rules
- *(iaedp-161)* Answer conflicts and errors of the board in one place
- *(iaedp-162)* Share the parsing of days and the building of new issues
- *(iaedp-163)* Give every resource of the board its own controller
- *(iaedp-164)* Send the board's requests through one helper
- *(iaedp-165)* Move the board's state out of the view helpers
- *(iaedp-166)* Split the board context into its parts

### 🧪 Testing

- *(pb-214)* Cover the tags on the cards with and without the tags plugin
- *(pb-609)* Cover the direction of the dependency lines and their legend
- *(pb-609)* Cover the direction, the levels and the legend of the dependency lines
- *(pb-213)* Cover the sticky headers, compact cards and collapsed rows
- *(pb-207)* Cover the release type setting, the milestones and their row
- *(pb-205)* Cover the card filters, the search and their address
- *(pb-203)* Cover the colors of the cards and the warning without a feature
- *(pb-405)* Cover the dimming rule and the ways to end the highlight
- *(pb-308)* Cover the breakdown form, its fields and the creating of tasks
- *(pb-307)* Cover the lists for person and iteration in the breakdown
- *(pb-402)* Cover the search, the creating and the PI change of a feature
- *(pb-301)* Cover the creating of a task in a cell and its form
- *(pb-303)* Cover the side panel of a card and saving its fields
- *(pb-308)* Check that every locale key the plugin uses is defined
- *(pb-902)* Show that a board change is an ordinary redmine change
- *(pb-1003)* Measure the board under load with k6
- *(pb-908)* Test the board in a real browser
- *(iaedp-164)* Test the board's scripts in the browser instead of reading them
- *(iaedp-164)* Start every browser test without a session
- *(pb-213)* Cover the row arrow, the project key and collapse all
- *(pb-216)* Cover the sticky row names and the hidden team rows
- *(pb-215)* Cover the two-line card, the initials and the plus
- *(pb-215)* Fix rubocop offenses in the new tests
- *(pb-217)* Cover the card limit and the link
- *(pb-218)* Cover the toolbar, the filter menus and the level choice
- *(pb-218)* Follow the new toolbar in the layout and filter tests
- *(pb-218)* Cover focus mode, the findings button and the more menu
- *(pb-219)* Cover the overview squares and the load bar
- *(pb-220)* Cover the side panel
- *(pb-220)* Cover the grouped findings
- *(pb-220)* Cover the unplanned tab
- *(pb-220)* Open the unplanned tab before looking for the backlog
- *(pb-220)* Cover the task tab
- *(pb-221)* Cover the live search
- *(pb-610)* Cover the lines menu
- *(pb-222)* Cover the edge and the tint of a card
- *(pb-222)* Use the lines mode select in the line tests
- *(pb-223)* Calculate the contrast and check the sizes in the css
- *(pb-224)* Cover the tags tooltip in the css
- *(pb-406)* Cover the menu on the feature
- *(pb-610)* Use the lines mode select in the line tests

### ⚙️ Miscellaneous Tasks

- *(pb-303)* Remove the message and style of the old breakdown line
- *(pb-307)* Merge the review fixes of pb-308
- *(pb-402)* Merge the review fixes of pb-307
- *(pb-301)* Merge the review fixes of pb-402
- *(pb-303)* Merge the review fixes of pb-301
- *(pb-405)* Merge main
- *(pb-203)* Merge main
- *(pb-205)* Merge main
- *(pb-207)* Merge main
- *(pb-213)* Merge main
- *(pb-609)* Merge main
- *(pb-214)* Merge main
- *(iaedp-158)* Lint the scripts with eslint
- *(iaedp-158)* Run rubocop and eslint in the pipeline
- *(iaedp-165)* Merge the test fix of iaedp-164
- *(iaedp-166)* Merge the test fix of iaedp-164
- *(pb-210)* Merge the E2E bug fixes from below
- *(pb-907)* Merge the E2E bug fixes from below
- *(pb-1003)* Merge the E2E bug fixes from below
- *(pb-508)* Merge the E2E bug fixes from below
- *(pb-703)* Merge the E2E bug fixes from below
- *(pb-908)* Merge the E2E bug fixes from below
- *(pb-909)* Merge the E2E bug fixes from below
- *(iaedp-158)* Merge the E2E bug fixes from below
- *(iaedp-159)* Merge the E2E bug fixes from below
- *(iaedp-160)* Merge the E2E bug fixes from below
- *(iaedp-161)* Merge the E2E bug fixes from below
- *(iaedp-162)* Merge the E2E bug fixes from below
- *(iaedp-163)* Merge the E2E bug fixes from below
- *(iaedp-164)* Merge the E2E bug fixes from below
- *(iaedp-165)* Merge the E2E bug fixes from below
- *(iaedp-166)* Merge the E2E bug fixes from below
- *(pb-217)* Merge pb-215 from below
- *(pb-217)* Merge the review fixes from below
- *(pb-218)* Merge the review fixes from below
- *(pb-219)* Merge the review fixes from below
- *(pb-220)* Merge the review fixes from below
- *(pb-220)* Merge the review fixes from below
- *(pb-220)* Merge the review fixes from below
- *(pb-221)* Merge the review fixes from below
- *(pb-610)* Merge the review fixes from below
- *(pb-222)* Merge the review fixes from below
- *(pb-223)* Merge the review fixes from below
- *(pb-224)* Merge the review fixes from below
- *(pb-406)* Merge the review fixes from below
## [1.3.0] - 2026-11-12

### 🚀 Features

- *(pb-607)* Draw dependency lines wider and mark violated ones
- *(pb-212)* Hide lanes of people without a team and without work
- *(pb-506)* Fill the capacity table by row or from the previous pi
- *(pb-108)* Read the estimate of a pi-feature from a custom field
- *(pb-801)* List the findings of the plan check in a panel on the board
- *(pb-701)* Review the spillovers of an iteration
- *(pb-702)* Carry over a spillover to the next iteration
- *(pb-704)* Show expected spillovers in the pi backlog before the pi starts

### 📚 Documentation

- *(pb-607)* Describe the two kinds of dependency line and their legend
- *(pb-212)* Describe which people get a lane
- *(pb-506)* Describe filling the capacity table
- *(pb-108)* Describe the feature estimate field
- *(pb-801)* Describe the plan check
- *(pb-701)* Describe the spillover review
- *(pb-702)* Describe carrying over and the two time reports
- *(pb-704)* Describe expected spillovers
## [1.2.1] - 2026-11-12

### 🐛 Bug Fixes

- *(pb-606)* Keep the estimate of a card on one line
## [1.2.0] - 2026-11-12

### 🚀 Features

- *(pb-604)* Order the cards of a cell by a rank field
- *(pb-601)* Create and remove dependencies from a card
- *(pb-602)* Show dependency lines between cards
- *(pb-404)* Rank the pi-features in a pi backlog
- *(pb-401)* Show the pi-features of a pi in a panel next to the board
- *(pb-306)* Break a PI-Feature down into tasks typed as name and days
- *(pb-208)* Show a lane per person under each team and assign by dropping on a lane
- *(pb-209)* Filter the lanes of the board by team and person, kept in the address
- *(pb-107)* Assign each person to one team
- *(pb-105)* Show efforts in days with an hours per day setting
- *(pb-501)* Maintain capacity per person and iteration
- *(pb-502)* Show load against capacity
- *(pb-505)* Take absences off the capacity and create them from the board
- *(pb-603)* Flag dependency conflicts on the cards
- *(pb-605)* Mark tasks that may overlap into the next iteration
- *(pb-606)* Forecast the dates of the work in a lane
- *(pb-505)* Show absences as bars on the lanes and edit them there

### 🐛 Bug Fixes

- *(pb-401)* Restore the styles and the documentation of the feature panel
- *(pb-208)* Show the unassigned lane only while it has cards
- *(pb-209)* Offer "only me" in the lane filter
- *(pb-404)* Name the feature trackers in the texts of the rank field

### 📚 Documentation

- *(pb-306)* Document the breakdown
- *(pb-208)* Document the lanes per person
- *(pb-209)* Document the lane filter
- *(pb-208)* Describe the lanes and the pi backlog in the board chapter of the readme
- *(pb-107)* Describe the team of a person
- *(pb-105)* Describe days and the hours per day setting
- *(pb-501)* Describe the capacity table
- *(pb-502)* Describe load against capacity
- *(pb-505)* Describe absences
- *(pb-603)* Describe dependency conflicts
- *(pb-605)* Describe the overlap field
- *(pb-606)* Describe the forecast and the rank field

### 🚜 Refactor

- *(pb-306)* Check the creation of tasks with the board permissions
- *(pb-604)* Remove the duplicated sort key of the grid
- *(pb-601)* Remove the issue number search from the issue page

### 🧪 Testing

- *(pb-306)* Cover the breakdown, the task line and creating tasks
- *(pb-208)* Cover the lanes, the assignee move and the refusal
- *(pb-209)* Cover the lane filter and its address parameters

### ⚙️ Miscellaneous Tasks

- End files with a newline and remove trailing whitespace
- Merge the sprint 2 stories (pb-606-forecast) into the board stack
- Merge the integrated board stack (pb-209-lane-filter) into the breakdown
- Fail the pipeline of a branch whose commits are not conventional commits
- Create the gitlab release of a version tag from the changelog
## [1.1.3] - 2026-10-29

### 🐛 Bug Fixes

- *(pb-302)* Say why a drop into a locked iteration is refused
- *(pb-201)* Let cells grow with their cards before they scroll
## [1.1.2] - 2026-10-29

### 🚀 Features

- *(pb-906)* Allow refreshing every 2 seconds without overlapping checks
## [1.1.1] - 2026-10-29

### 🐛 Bug Fixes

- *(pb-906)* Show the last update in the viewer's local time
## [1.1.0] - 2026-10-29

### 🚀 Features

- *(pb-903)* Refuse moves of cards that changed in the meantime
- *(pb-906)* Refresh the board automatically
## [1.0.0] - 2026-10-29

### 🚀 Features

- Added tests for the requirements
- *(pb-101)* Include the issues of all subprojects in the board
- *(pb-901)* Check board and redmine permissions for every change
- *(pb-901)* Show the board read-only without edit permission
- *(pb-901)* Reserve board write permissions for project members
- *(pb-102)* Choose feature and task trackers in the plugin settings
- *(pb-102)* Load tasks and features by their configured trackers
- *(pb-102)* Point to the plugin settings when trackers are missing
- *(pb-104)* Configure the iteration name pattern and start dates
- *(pb-104)* Derive PIs and iterations from version names and dates
- *(pb-103)* Choose subprojects or a custom field as team source
- *(pb-103)* Derive team rows and map issues to teams
- *(pb-105)* Map the pi and remaining estimate custom fields
- *(pb-105)* Read pi, estimate and remaining estimate through the board context
- *(pb-104)* Keep the pi and iteration of tasks in custom fields

### 🐛 Bug Fixes

- Localisation english
- Bug that fails pipeline
- *(pb-901)* Respect workflow read-only fields when checking edits
- *(pb-901)* Limit board changes to the board's project tree and check both sides of a relation
- *(pb-104)* Count each iteration of a pi only once
- *(pb-104)* Keep the settings page safe from slow patterns and any pi name
- *(pb-103)* Require the team field for all task trackers and board projects
- *(pb-103)* Refuse team moves that would make redmine drop data
- *(pb-103)* Leave closed subprojects off the board
- *(pb-103)* Return no team attributes without a team field
- *(pb-105)* Require mapped fields for their trackers and board projects
- *(pb-105)* Return no pi attributes without a pi field and memoize field lookups
- *(pb-201)* Build the board from the board context and save moves to issues
- *(pb-202)* Show the remaining estimate from the mapped field on cards

### 📚 Documentation

- Add contributing guide
- Add changelog
- *(pb-101)* Explain board scope and safe install
- *(pb-901)* Document board permissions
- *(pb-102)* Document the tracker settings
- *(pb-102)* Note that the plugin settings are global
- *(pb-104)* Document the PI and iteration settings
- *(pb-103)* Document the team settings
- *(pb-105)* Document the custom field settings

### 🚜 Refactor

- *(pb-104)* List every configuration problem on the board

### 🧪 Testing

- *(pb-101)* Cover the program board menu entry
- *(pb-105)* Drop fixture declarations that redmine already loads

### ⚙️ Miscellaneous Tasks

- Pin git-cliff with mise
- Add git-cliff configuration
- Deploy main to pi-test and release tags to pi-demo
## [0.1.0] - 2026-10-22

### 🚀 Features

- Register plugin with redmine
- Add program board project module and permissions
- Add program board page and project menu entry

### 📚 Documentation

- Add installation guide

### 🧪 Testing

- Cover program board access control

### ⚙️ Miscellaneous Tasks

- Run plugin tests in gitlab ci
- Fix yaml quoting in database config step
