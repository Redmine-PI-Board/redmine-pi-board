# Adds the number search to the relation form of an issue's page.
class PiBoardHooks < Redmine::Hook::ViewListener
  render_on :view_issues_show_details_bottom, partial: 'hooks/pi_board/issue_search'
end