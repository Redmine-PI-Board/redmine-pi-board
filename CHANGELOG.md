## [2.1.0] - 2026-12-02

### 🚀 Features

- Show the plugin as pi board
- Add a german translation
- Add demo data for a board to try
- Show that a blank feature estimate field means estimated time
- Take the remaining estimate from redmine's estimated remaining time
- Keep the iteration calendar in the plugin instead of versions
- Say where to change redmine's estimated remaining time

### 🐛 Bug Fixes

- Stop switching ruby's yjit on from the plugin settings
- Keep the demo data command from flooding the terminal with log lines
- Tie the calendar labels to their choices

### 📚 Documentation

- *(ai-workflow)* Describe ai-assisted development
- Publish the plugin under the gnu gpl, version 2 or later
- Add a security policy, a code of conduct and templates
- Slim the readme down to what a newcomer needs
- Rewrite the contributor guide for people outside the team
- Write down the design decisions
- Record the reasons behind the project's decisions
- Name redmine 7.0.3 where the documentation names the version

### ⚡ Performance

- Rebuild no lane for a card without an assignee or an iteration

### 🚜 Refactor

- Resolve the sonarqube findings in the board scripts
- Explain the code without story numbers
- Build the board's data in a class of its own
- Split the board's state and limit the size of ruby code
- Put every controller of the board on the shared base
- Read the settings for a project
- Move the load test's seed out of lib
- Move the check of the settings into a class of its own
- Split the write path and the planner into named steps
- Split the building of the board's data by part of the board
- Name the steps of the update of the board's state
- Drop the unused parameter of the breakdown's list helper
- Let an iteration come from any record

### 🧪 Testing

- Name the board's feature tests and check the plugin's conventions
- Split the browser tests by feature
- Cover every line and pin the refusal of an unknown person

### ⚙️ Miscellaneous Tasks

- Show rubocop, eslint and brakeman findings in merge requests
- Report test coverage in merge requests
- Run gitlab sast and secret detection
- Pin ruby 4.0.10 for development
- Run the tests on parallel processes
- Skip the tests and checks when a push only changes docs
- *(ai-workflow)* Add instructions for ai coding agents
- *(ai-workflow)* Add claude code settings and lint hook
- Run merge request pipelines for branches with an open merge request
- Send main and merge requests to sonarqube
- Send the test coverage to sonarqube as simplecov json
- Measure sonarqube's coverage on the files simplecov tracks
- Run the checks when sonar-project.properties changes
- Add a compose file for a local redmine with the plugin
- Take the maintainers' servers from variables
- Check the uninstall and test on other rubies, redmine's branches and mysql
- Keep the pinned tool versions current with renovate
- Check the uninstall before the tests
- Drop the list of exemptions from the size limits
- Run Renovate with its full image so it can update package-lock.json
## [2.0.0] - 2026-11-27

### 🚀 Features

- Show the tags of an issue on its card
- Draw the dependency lines from the dependent task to its predecessor
- Draw the dependency lines from the dependent task and colour them by level
- Keep the headers of a large board in view and let it get denser
- Show the releases of the versions as milestones above the teams
- Filter the cards by status and search them
- Color every card by its PI-Feature
- Dim the cards outside the selected PI-Feature
- Enter the task of a breakdown in separate fields
- Assign the tasks of a breakdown from the dialog
- Add, create and remove the features of a PI
- Create a task in a cell of the board
- Edit a task in a side panel of its card
- List the pi-features without tasks in the plan check
- Grade every dependency as red, orange or blue
- Show the levels on the cards, the lines and in the plan check
- Show a summary board of the done pi-features by product and iteration
- Add a websocket server for live updates and its setting
- Refresh the open boards when an issue or a relation changes
- Seed boards of realistic size for the load test
- Read the rows of a csv file or an excel workbook
- Import the capacities of a pi from a spreadsheet with a preview
- Carry a spillover over as a follow-up task
- Draw the board in the browser from its data
- Turn on yjit with an administrator setting
- Log which issues changed for the boards
- Update the board by changes only
- Keep the row names in view and collapse a team
- Show the number of cards under the row name
- Draw a card in two lines and show only what is there
- Show the first cards of a cell and a link for the rest
- One toolbar with filter menus and a level choice
- Add focus mode, the findings button and the more menu
- Add the overview level with a square per card
- Add the side panel with the features and the plan check
- Group the findings of the plan check by person and iteration
- Move the pi backlog into the unplanned tab
- Show the card in a task tab instead of a dialog
- Search while typing with a count and a jump to the matches
- Choose which dependency lines to draw and string the cells in the overview
- Let the left edge of a card mean the feature and show the state as a tint and a symbol
- Make card text larger, darker and the buttons on a card 24 px
- Show the extra tags of a card in a tooltip
- Move remove from pi into a menu on the feature
- Know the public holidays from the plugin settings
- Skip public holidays in the forecast
- Show public holidays in the iteration columns
- Sort, group and filter the pi-features panel
- Filter products and show partly done features on the summary
- Propose fixes for red dependencies
- Propose a plan for the unplanned tasks
- Summarize a capacity import and warn about what it skips
- Collapse an iteration to a narrow strip
- Offer redmine's built-in priority as the feature priority source

### 🐛 Bug Fixes

- Show no tags when additional tags has issue tags switched off
- Also take milestones from versions shared with the board's project
- Match a searched issue number exactly
- Refuse estimates that are no number and keep the current person
- Keep the person, team and iteration of a task when one list changes
- Define the labels and messages of the breakdown form
- Keep the cached board apart for users who see other issues
- Refresh the cached data when a role's permissions change
- Search the candidates of a dependency in the database
- Narrow the feature list of add task also in safari
- Let an open breakdown follow the board's refresh
- Show the relation to a follow-up in both histories
- End live updates when the session ends
- Never fail a board page over the pre-render's list
- Give every board action a message that fits it
- Save a person or an iteration chosen in the breakdown
- Warn on both cards of a red dependency the forecast flags
- Refuse unreadable capacity files with a message
- Refuse a follow-up when the workflow forbids the close status
- Write whole days into an integer feature estimate field
- Make the arrow the row button and add collapse all
- Fix the click handler and the lint errors in the row layout
- Add the texts of the cell link
- Keep the percent of a load a plain division
- Wrap a long subject onto a second line
- Say only what is set on the second line of a card
- Count the hidden cards in translatable texts
- Apply the filter menus with a button
- Fit the board again when the toolbar or a message changes
- Finish the toolbar menus and the message box
- Count the cards of every cell and row and offer "show all"
- Draw the overview with 8 px squares in every card state
- Start the side panel closed on small windows
- Count the features and fold and narrow the plan check
- List features with nothing unplanned only on request
- Open the task tab at once and close it with escape
- Keep the task open after a save and end the selection on close
- Put the search count in one translatable text
- Step through the matches with buttons and open hidden findings
- End the line of a card behind "+ n more" at that link
- Keep the board's choices per project
- Select a cell in the overview and count lines at "+ n more"
- Give a card without a feature a dotted edge
- Keep a line within the last column inside the board
- Keep a one-line card at 42 px with the dependencies in line 2
- Keep an empty cell low
- Fit the overview of 2,250 cards on about one screen
- Put the panel button in the toolbar and keep features on one line
- Answer a dependency change in the task tab
- Show the breakdown form as one line with add set apart
- No warning for one person's dependent tasks in order
- Never propose an iteration that is already over
- Rank only the moved feature of the pi's own backlog
- Keep compact cards 22 px high with a dependency button
- Give the load test role the workflow of its trackers
- Keep a release at the end of the pi on the summary
- Keep the name of a collapsed iteration above the team loads

### 📚 Documentation

- Describe capacities as net of planned time off
- Describe the tags on the cards
- Describe the direction and the levels of the dependency lines
- Describe the layout of a large board
- Keep the large board paragraph apart from the next one
- Describe the milestones and their settings
- Keep the milestones paragraph apart from the next one
- Describe the card filters and the search
- Document the colors of the cards
- Document the dimming of the cards
- Describe the breakdown form
- Describe the assignment in the breakdown dialog
- Describe adding, creating and removing features of a PI
- Describe the creating of a task in a cell
- Describe the side panel of a card
- Put the side panel paragraph before the dependencies
- Describe the pi-features without tasks in the plan check
- Describe redmine as the only plan
- Describe the three levels of dependency warnings
- Describe the pi summary
- Describe live updates and what the servers must allow
- Describe how the board stays fast with many open boards
- Record the board's size and speed
- Describe importing the capacities
- Describe carrying over as a follow-up task
- Describe the board drawn in the browser and yjit
- Describe the updates by changes
- Describe the style checks
- Describe where the board's controllers are
- Say where the board's state is
- Describe collapse all and the per-project memory
- Describe public holidays
- Record the speed with live updates on every board
- Add the user guide as zensical pages
- Explain the built-in priority and the derived priority of features

### ⚡ Performance

- Build the feature colors only once per board refresh
- Read the board's custom field values without building redmine's field lists
- Render the board once per change for all open boards
- Render the data of the open boards ahead after a change
- Skip drawing the cards of cells out of view
- Keep the board's data compressed in the cache
- Compute the board's stamp from aggregates
- Send the urls of the cards as patterns
- Look up what every card needs once
- Reuse the pi-features and the working days within a render
- Look up the boards of a change once
- Share the check of an update with the refreshes right after it
- Show a live update on the other boards sooner

### 🚜 Refactor

- Remove the flagged line style that the levels replaced
- Move the comment of the breakdown action back to it
- Write the issue link of a breakdown task plainly
- Let other pages read the pi-features of a pi
- Build the feature panel and the plan check from items
- Follow redmine's rubocop rules
- Answer conflicts and errors of the board in one place
- Share the parsing of days and the building of new issues
- Give every resource of the board its own controller
- Send the board's requests through one helper
- Move the board's state out of the view helpers
- Split the board context into its parts

### 🧪 Testing

- Cover the tags on the cards with and without the tags plugin
- Cover the direction of the dependency lines and their legend
- Cover the direction, the levels and the legend of the dependency lines
- Cover the sticky headers, compact cards and collapsed rows
- Cover the release type setting, the milestones and their row
- Cover the card filters, the search and their address
- Cover the colors of the cards and the warning without a feature
- Cover the dimming rule and the ways to end the highlight
- Cover the breakdown form, its fields and the creating of tasks
- Cover the lists for person and iteration in the breakdown
- Cover the search, the creating and the PI change of a feature
- Cover the creating of a task in a cell and its form
- Cover the side panel of a card and saving its fields
- Check that every locale key the plugin uses is defined
- Show that a board change is an ordinary redmine change
- Measure the board under load with k6
- Test the board in a real browser
- Test the board's scripts in the browser instead of reading them
- Start every browser test without a session
- Cover the row arrow, the project key and collapse all
- Cover the sticky row names and the hidden team rows
- Cover the two-line card, the initials and the plus
- Fix rubocop offenses in the new tests
- Cover the card limit and the link
- Cover the toolbar, the filter menus and the level choice
- Follow the new toolbar in the layout and filter tests
- Cover focus mode, the findings button and the more menu
- Cover the overview squares and the load bar
- Cover the side panel
- Cover the grouped findings
- Cover the unplanned tab
- Open the unplanned tab before looking for the backlog
- Cover the task tab
- Cover the live search
- Cover the lines menu
- Cover the edge and the tint of a card
- Use the lines mode select in the line tests
- Calculate the contrast and check the sizes in the css
- Cover the tags tooltip in the css
- Cover the menu on the feature
- Use the lines mode select in the line tests
- Let every board refresh after a live update in the load test
- Keep the suite independent of the customer's plugins

### ⚙️ Miscellaneous Tasks

- Remove the message and style of the old breakdown line
- Lint the scripts with eslint
- Run rubocop and eslint in the pipeline
- *(release)* Leave merge commits out of the changelog
- Run the suite with the customer's plugins as well
- Deploy release tags to pi-test as well
- Publish the user guide with gitlab pages
## [1.3.0] - 2026-11-12

### 🚀 Features

- Draw dependency lines wider and mark violated ones
- Hide lanes of people without a team and without work
- Fill the capacity table by row or from the previous pi
- Read the estimate of a pi-feature from a custom field
- List the findings of the plan check in a panel on the board
- Review the spillovers of an iteration
- Carry over a spillover to the next iteration
- Show expected spillovers in the pi backlog before the pi starts

### 📚 Documentation

- Describe the two kinds of dependency line and their legend
- Describe which people get a lane
- Describe filling the capacity table
- Describe the feature estimate field
- Describe the plan check
- Describe the spillover review
- Describe carrying over and the two time reports
- Describe expected spillovers
## [1.2.1] - 2026-11-12

### 🐛 Bug Fixes

- Keep the estimate of a card on one line
## [1.2.0] - 2026-11-12

### 🚀 Features

- Order the cards of a cell by a rank field
- Create and remove dependencies from a card
- Show dependency lines between cards
- Rank the pi-features in a pi backlog
- Show the pi-features of a pi in a panel next to the board
- Break a PI-Feature down into tasks typed as name and days
- Show a lane per person under each team and assign by dropping on a lane
- Filter the lanes of the board by team and person, kept in the address
- Assign each person to one team
- Show efforts in days with an hours per day setting
- Maintain capacity per person and iteration
- Show load against capacity
- Take absences off the capacity and create them from the board
- Flag dependency conflicts on the cards
- Mark tasks that may overlap into the next iteration
- Forecast the dates of the work in a lane
- Show absences as bars on the lanes and edit them there

### 🐛 Bug Fixes

- Restore the styles and the documentation of the feature panel
- Show the unassigned lane only while it has cards
- Offer "only me" in the lane filter
- Name the feature trackers in the texts of the rank field

### 📚 Documentation

- Document the breakdown
- Document the lanes per person
- Document the lane filter
- Describe the lanes and the pi backlog in the board chapter of the readme
- Describe the team of a person
- Describe days and the hours per day setting
- Describe the capacity table
- Describe load against capacity
- Describe absences
- Describe dependency conflicts
- Describe the overlap field
- Describe the forecast and the rank field

### 🚜 Refactor

- Check the creation of tasks with the board permissions
- Remove the duplicated sort key of the grid
- Remove the issue number search from the issue page

### 🧪 Testing

- Cover the breakdown, the task line and creating tasks
- Cover the lanes, the assignee move and the refusal
- Cover the lane filter and its address parameters

### ⚙️ Miscellaneous Tasks

- End files with a newline and remove trailing whitespace
- Merge the sprint 2 stories (pb-606-forecast) into the board stack
- Merge the integrated board stack (pb-209-lane-filter) into the breakdown
- Fail the pipeline of a branch whose commits are not conventional commits
- Create the gitlab release of a version tag from the changelog
## [1.1.3] - 2026-10-29

### 🐛 Bug Fixes

- Say why a drop into a locked iteration is refused
- Let cells grow with their cards before they scroll
## [1.1.2] - 2026-10-29

### 🚀 Features

- Allow refreshing every 2 seconds without overlapping checks
## [1.1.1] - 2026-10-29

### 🐛 Bug Fixes

- Show the last update in the viewer's local time
## [1.1.0] - 2026-10-29

### 🚀 Features

- Refuse moves of cards that changed in the meantime
- Refresh the board automatically
## [1.0.0] - 2026-10-29

### 🚀 Features

- Added tests for the requirements
- Include the issues of all subprojects in the board
- Check board and redmine permissions for every change
- Show the board read-only without edit permission
- Reserve board write permissions for project members
- Choose feature and task trackers in the plugin settings
- Load tasks and features by their configured trackers
- Point to the plugin settings when trackers are missing
- Configure the iteration name pattern and start dates
- Derive PIs and iterations from version names and dates
- Choose subprojects or a custom field as team source
- Derive team rows and map issues to teams
- Map the pi and remaining estimate custom fields
- Read pi, estimate and remaining estimate through the board context
- Keep the pi and iteration of tasks in custom fields

### 🐛 Bug Fixes

- Localisation english
- Bug that fails pipeline
- Respect workflow read-only fields when checking edits
- Limit board changes to the board's project tree and check both sides of a relation
- Count each iteration of a pi only once
- Keep the settings page safe from slow patterns and any pi name
- Require the team field for all task trackers and board projects
- Refuse team moves that would make redmine drop data
- Leave closed subprojects off the board
- Return no team attributes without a team field
- Require mapped fields for their trackers and board projects
- Return no pi attributes without a pi field and memoize field lookups
- Build the board from the board context and save moves to issues
- Show the remaining estimate from the mapped field on cards

### 📚 Documentation

- Add contributing guide
- Add changelog
- Explain board scope and safe install
- Document board permissions
- Document the tracker settings
- Note that the plugin settings are global
- Document the PI and iteration settings
- Document the team settings
- Document the custom field settings

### 🚜 Refactor

- List every configuration problem on the board

### 🧪 Testing

- Cover the program board menu entry
- Drop fixture declarations that redmine already loads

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
