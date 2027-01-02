# The interest test of an idea, for the team (`GET /api/v1/my/academy/ideas/:id/interest`):
# what the public page asks, its link, and what the answers say. The comments come with
# a first name; an e-mail address is never given.
class AcademyIdeaInterestResource
  include Alba::Resource

  root_key :academy_idea_interest

  attribute(:tabs) { |_| AcademyActivitiesResource.tabs }
  attribute(:idea) { |i| { id: i.id, title: i.title, period: i.period, break_even: AcademyIdeaResource.price(i)&.dig(:break_even) } }
  attribute(:test) { |i| i.interest_test && AcademyIdeaInterestResource.test(i.interest_test) }
  # What the form opens with, as long as there is no test.
  attribute(:suggestion) { |i| AcademyIdeaInterestResource.suggestion(i) }

  INTRO = 400

  def self.suggestion(idea)
    {
      question: I18n.t("interest_test.default_question", title: idea.title.truncate(120)),
      intro: idea.audience.to_plain_text.squish.truncate(INTRO, separator: " "),
      periods: [ idea.period.truncate(InterestTest::MAX_PERIOD_LENGTH).presence ].compact,
      price_cents: (idea.price.selected_price_incl_vat_cents if idea.own_price?)
    }
  end

  def self.test(test)
    rows = test.answers.to_a
    {
      question: test.question, intro: test.intro, periods: test.periods, price_cents: test.price_cents, open: test.open?,
      url: Rails.application.routes.url_helpers.public_interest_url(test.token, **ActionMailer::Base.default_url_options),
      total: rows.size, since: (rows.map(&:created_at).min || test.created_at).to_date, to_notify: test.to_notify,
      period_counts: test.period_counts, price_counts: test.price_counts,
      comments: rows.select { |a| a.comment.present? }.sort_by(&:created_at).reverse.map { |a| { id: a.id, text: a.comment, first_name: a.first_name.presence } }
    }
  end

  # The short version, on the page and on the card of the idea.
  def self.summary(idea)
    test = idea.interest_test
    test && { total: test.answers.size, open: test.open?, to_notify: test.to_notify, preferred_period: test.preferred&.dig(:label) }
  end
end
