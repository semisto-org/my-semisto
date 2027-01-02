# The one e-mail promised to the people who answered an interest test: the activity
# happens, registrations are open. Each person once (`InterestAnnouncementJob`).
class InterestMailer < ApplicationMailer
  helper_method :price

  def self.price(cents)
    amount = (cents % 100).zero? ? (cents / 100).to_s : format("%.2f", cents / 100.0).tr(".", ",")
    "#{amount} €"
  end

  def registrations_open(answer, project)
    list = project.training_root.recordable
    @answer = answer
    @project = project
    @venue = project.training_location
    @price_cents = list.base_category&.price_cents.to_i
    @dates = [ project.starts_on, project.ends_on ].compact.uniq
    @url = public_registration_url(list.registration_token)
    mail(to: answer.email, reply_to: ExperienceMailer::ACADEMY_INBOX, subject: t("interest_test.mailer.subject", title: project.name))
  end

  private

  def price(cents) = self.class.price(cents)
end
