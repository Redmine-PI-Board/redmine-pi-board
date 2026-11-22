# frozen_string_literal: true

require_relative '../test_helper'

# Every text the plugin shows comes from a locale (CONTRIBUTING.md). A key that is used but not
# defined shows up as "translation missing" on the page, and tests that compare with l(:key) do
# not notice, because they get the same placeholder.
class PiBoardLocalesTest < ActiveSupport::TestCase
  APP = File.expand_path('../../app', __dir__)

  def test_every_key_the_plugin_uses_is_defined
    used = Dir[File.join(APP, '**', '*.{rb,erb}')].flat_map { |file| File.read(file).scan(/\bl\(:(\w+)/).flatten }.uniq
    missing = used.reject { |key| I18n.exists?(key, :en) }

    assert_empty missing.sort, 'locale keys used in app/ but missing from config/locales/en.yml'
  end
end
