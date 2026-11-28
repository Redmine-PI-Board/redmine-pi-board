# frozen_string_literal: true

require_relative '../test_helper'

# Every text the plugin shows comes from a locale (CONTRIBUTING.md). A key that is used but not
# defined shows up as "translation missing" on the page, and tests that compare with l(:key) do
# not notice, because they get the same placeholder.
class PiBoardLocalesTest < ActiveSupport::TestCase
  ROOT = File.expand_path('../..', __dir__)
  # The plugin's own keys wherever they are named: in l(:key), handed to PiBoardTexts, or as the
  # code of a configuration problem. A key that ends with "_" is the start of a composed one.
  KEY = /:((?:label|text|field|notice|error|button)_pi_board_\w+|label_program_board|permission_\w+|project_module_\w+)/

  def test_every_key_the_plugin_uses_is_defined
    files = Dir[File.join(ROOT, '{app,lib}', '**', '*.{rb,erb}')] + [File.join(ROOT, 'init.rb')]
    used = files.flat_map { |file| File.read(file).scan(KEY).flatten }.uniq.reject { |key| key.end_with?('_') }
    missing = used.reject { |key| I18n.exists?(key, :en) }

    assert_operator used.size, :>, 300
    assert_empty missing.sort, 'locale keys used in the plugin but missing from config/locales/en.yml'
  end

  # A translation is complete: it has the texts of en.yml, each with the same placeholders and the
  # same forms for one and many. A text that is missing would be shown in English by Redmine.
  def test_every_translation_has_the_texts_of_the_english_one
    english = YAML.load_file(File.join(ROOT, 'config/locales/en.yml')).fetch('en')
    translations = Dir[File.join(ROOT, 'config/locales/*.yml')].map { |file| File.basename(file, '.yml') } - ['en']

    assert_includes translations, 'de'
    translations.each do |language|
      texts = YAML.load_file(File.join(ROOT, "config/locales/#{language}.yml")).fetch(language)

      assert_empty english.keys - texts.keys, "#{language}.yml lacks texts of en.yml"
      assert_empty texts.keys - english.keys, "#{language}.yml has texts that en.yml does not have"
      different = english.keys.reject { |key| shape(english[key]) == shape(texts[key]) }
      assert_empty different, "#{language}.yml: other placeholders or plural forms than en.yml"
    end
  end

  # The placeholders of a text, and for a text with a number its forms with theirs.
  def shape(text)
    text.is_a?(Hash) ? text.transform_values { |form| shape(form) } : text.to_s.scan(/%\{\w+\}/).sort
  end
end
