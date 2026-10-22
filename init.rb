Redmine::Plugin.register :redmine_pi_board do
  name 'SAFe Program Board'
  author 'Diego Varela, Michael Laue'
  description 'SAFe program board for PI Planning and Iteration Planning'
  version '0.1.0'
  requires_redmine version_or_higher: '7.0.0'

  project_module :program_board do
    permission :view_program_board, {}, read: true
    permission :edit_program_board, {}
    permission :manage_capacity, {}
  end
end
