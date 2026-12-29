# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# Texts that were still English
class TranslationsTest < ActiveSupport::TestCase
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
end
