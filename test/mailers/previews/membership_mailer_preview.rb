# Preview all emails at http://localhost:3000/rails/mailers/membership_mailer
class MembershipMailerPreview < ActionMailer::Preview
  # Preview this email at http://localhost:3000/rails/mailers/membership_mailer/welcome
  def welcome
    MembershipMailer.welcome(MemberEnrollment.take)
  end

  # Preview at http://localhost:3000/rails/mailers/membership_mailer/monthly_news
  def monthly_news
    recording = Recording.where(recordable_type: "Message").order(id: :desc)
                         .find { |r| MySemisto::MonthlyNews.news_item?(r) } ||
                Recording.where(recordable_type: "Message").last
    MembershipMailer.monthly_news(recording, Member.take)
  end

  # Preview this email at http://localhost:3000/rails/mailers/membership_mailer/renewal
  def renewal
    fee = MembershipFee.pending.joins(:payments).merge(Payment.where(status: "pending")).first ||
          MembershipFee.take
    MembershipMailer.renewal(fee)
  end

  # Preview this email at http://localhost:3000/rails/mailers/membership_mailer/reminder
  def reminder
    fee = MembershipFee.pending.joins(:payments).merge(Payment.where(status: "pending")).first ||
          MembershipFee.take
    MembershipMailer.reminder(fee)
  end

  # Preview this email at http://localhost:3000/rails/mailers/membership_mailer/payment_confirmation
  def payment_confirmation
    MembershipMailer.payment_confirmation(MembershipFee.paid.first || MembershipFee.take)
  end

  # Preview at http://localhost:3000/rails/mailers/membership_mailer/welcome_paid
  def welcome_paid
    MembershipMailer.welcome_paid(MembershipFee.paid.where(source: "paid_online").first || MembershipFee.take)
  end
  # Preview at http://localhost:3000/rails/mailers/membership_mailer/academy_welcome
  def academy_welcome
    fee = MembershipFee.where(source: "offered_activity").where.not(participant_id: nil).first
    enrollment = fee&.member_enrollment || MemberEnrollment.take
    MembershipMailer.academy_welcome(enrollment, fee&.participant || Participant.take)
  end

  # Preview at http://localhost:3000/rails/mailers/membership_mailer/effectif_request_confirmation
  def full_member_request_confirmation
    MembershipMailer.full_member_request_confirmation(sample_headcount_request)
  end

  # Preview at http://localhost:3000/rails/mailers/membership_mailer/effectif_request_admin_alert
  def full_member_request_admin_alert
    request = sample_headcount_request
    admin = request.hub.memberships.where(role: "admin").first&.user || User.take
    MembershipMailer.full_member_request_admin_alert(request, admin)
  end

  private

  # Une demande réelle si la base en a une, sinon un échantillon non persisté.
  def sample_headcount_request
    FullMemberRequest.first || begin
      enrollment = MemberEnrollment.take
      FullMemberRequest.new(member_enrollment: enrollment, hub: enrollment.hub,
                          motivation: "J'ai envie de m'impliquer dans la gouvernance.",
                          created_at: Time.current)
    end
  end
end
