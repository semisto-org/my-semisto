# The channels offered by « Comment as-tu connu cette formation ? », the question
# asked on every Academy registration form (Michael, 2026-12-24). Several choices
# are allowed; `other` comes with a few words of free text.
module ReferralChannel
  KEYS = %w[social_media newsletter website word_of_mouth other].freeze
  OTHER = "other".freeze
  OTHER_MAX_LENGTH = 200

  module_function

  def label(key) = I18n.t("academio.referral.channels.#{key}")
  def question = I18n.t("academio.referral.question")

  # What a public form sent, reduced to known channels in the form's order.
  def clean(raw) = KEYS & Array(raw).map(&:to_s)

  # The free text only counts when « Autre » is ticked.
  def clean_other(channels, raw)
    channels.include?(OTHER) ? raw.to_s.squish.first(OTHER_MAX_LENGTH) : ""
  end
end
