# frozen_string_literal: true

# The paths of the plugin and of Redmine for code that runs outside a view: the
# board's data is also built in a background job, where there is no request to
# take Redmine's sub-path from. script_name is that sub-path ("" at the root).
class PiBoardUrls
  include Rails.application.routes.url_helpers

  attr_reader :script_name

  def initialize(script_name = Redmine::Utils.relative_url_root)
    @script_name = script_name.to_s
  end

  def default_url_options
    { script_name: script_name }
  end
end
