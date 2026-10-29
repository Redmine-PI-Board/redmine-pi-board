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
