# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# Texts that were still English
class TranslationsTest < ActiveSupport::TestCase
  # No fixtures: Redmine's fixtures :all would stay behind for the tests of the plugin, which have their own
  self.fixture_table_names = []

  # Words that are not the term of Redmine, or not the term the other texts use
  OTHER_WORDS = { 'es' => /basadas en asunto/ }.freeze
  TEXTS = {
    'es' => {
      'field_recurrence_of' => 'Recurrencia de',
      'settings.issue_recurrences.journal_modes.never' => 'nunca',
      'settings.issue_recurrences.journal_modes.always' => 'siempre',
      'settings.issue_recurrences.journal_modes.on_reopen' => 'solo al reabrir'
    }
  }.freeze

  TEXTS.each do |locale, texts|
    define_method("test_#{locale}_texts_are_translated") do
      texts.each { |key, text| assert_equal text, ::I18n.t(key, locale: locale), key }
    end
  end

  OTHER_WORDS.each do |locale, words|
    define_method("test_#{locale}_uses_one_word_for_every_term") do
      assert_empty texts(locale).select { |_, text| text.match?(words) }
    end
  end

  private

  # Every text of this plugin in one language: { 'label_x' => 'X', 'label_y.one' => 'Y' }
  def texts(locale)
    flatten(YAML.load_file(File.expand_path("../../config/locales/#{locale}.yml", __dir__))[locale])
  end

  def flatten(tree, prefix = nil)
    tree.each_with_object({}) do |(key, value), all|
      path = [prefix, key].compact.join('.')
      value.is_a?(Hash) ? all.merge!(flatten(value, path)) : all[path] = value.to_s
    end
  end
end
