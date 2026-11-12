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
