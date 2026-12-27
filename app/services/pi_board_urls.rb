# frozen_string_literal: true

# The paths of the plugin and of Redmine for code that runs outside a view, as the
# board's data is built. script_name is Redmine's sub-path ("" at the root).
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
