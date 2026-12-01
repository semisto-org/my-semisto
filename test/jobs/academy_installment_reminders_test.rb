require "test_helper"

# Échéancier (2026-10-20) — les rappels d'échéance : J-7 avant, J+3 après si
# rien n'est arrivé, une seule fois chacun, copie à formations@semisto.org.
class AcademyInstallmentRemindersTest < ActiveJob::TestCase
  include ActionMailer::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @user = @hub.users.first
    @type = @hub.training_types.create!(name: "Focus")
    @activity = Project.create!(hub: @hub, name: "Focus sur mon jardin-forêt", kind: "academy",
      registration_mode: "open", academy_status: "confirmed", creator: @user, training_type: @type)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Camille", email: "camille@example.com")
    @participant = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: Participant.new(contact: contact, status: "registered", source: "manual")).recordable
    @today = Date.new(2026, 11, 28)
    @plan = PaymentPlan.define!(@participant, [
      { amount_cents: 12_000, due_on: Date.new(2026, 10, 20) },
      { amount_cents: 40_000, due_on: Date.new(2026, 12, 5) },
      { amount_cents: 20_000, due_on: Date.new(2027, 2, 5) }
    ])
  end

  test "J-7 : le rappel de l'échéance part une fois, copie à formations@" do
    assert_enqueued_email_with AcademyMailer, :installment_reminder, args: [ @plan.payment_installments.second, "upcoming" ] do
      AcademyLifecycleEmailsJob.perform_now(on: @today)
    end
    assert_no_enqueued_emails { AcademyLifecycleEmailsJob.perform_now(on: @today) }

    mail = AcademyMailer.installment_reminder(@plan.payment_installments.second, "upcoming")
    assert_equal [ "camille@example.com" ], mail.to
    assert_equal [ "formations@semisto.org" ], mail.cc
    assert_equal [ "formations@semisto.org" ], mail.reply_to
    assert_includes mail.subject, "5 décembre"
    assert_includes mail.html_part.body.to_s, "/pay/#{@plan.payment_installments.second.payment.pay_token}"
  end

  test "J+3 : l'échéance non réglée est relancée ; réglée, rien ne part" do
    overdue_day = Date.new(2026, 12, 8)
    assert_enqueued_email_with AcademyMailer, :installment_reminder, args: [ @plan.payment_installments.second, "overdue" ] do
      AcademyLifecycleEmailsJob.perform_now(on: overdue_day)
    end

    @plan.payment_installments.third.mark_paid!
    assert_no_enqueued_emails { AcademyLifecycleEmailsJob.perform_now(on: Date.new(2027, 1, 29)) }
  end

  test "le réglage du type coupe les rappels d'échéance" do
    @type.update!(email_settings: { "installments" => "0" })
    assert_no_enqueued_emails { AcademyLifecycleEmailsJob.perform_now(on: @today) }
  end

  test "une inscription annulée n'est pas relancée" do
    @participant.update!(status: "cancelled")
    assert_no_enqueued_emails { AcademyLifecycleEmailsJob.perform_now(on: @today) }
  end

  test "avec un échéancier, la relance de solde J-7 avant la séance se tait" do
    Recording.compose!(bucket: @activity, creator: @user,
      parent: @activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording,
      recordable: ScheduleEntry.new(starts_at: (Date.new(2027, 1, 10)).to_time.change(hour: 10)))
    deliveries = AcademyLifecycleEmailsJob.perform_now(on: Date.new(2027, 1, 3))
    assert_not AcademyEmailDelivery.exists?(participant: @participant, kind: "balance"), deliveries.inspect
    assert AcademyEmailDelivery.exists?(participant: @participant, kind: "reminder")
  end

  test "l'échéancier envoyé à la main liste les échéances et le lien de la première due" do
    mail = AcademyMailer.payment_plan(@plan)
    assert_equal [ "formations@semisto.org" ], mail.cc
    body = mail.html_part.body.to_s
    assert_includes body, "5 février 2027"
    assert_includes body, "/pay/#{@plan.payment_installments.first.payment.pay_token}"
  end
end
