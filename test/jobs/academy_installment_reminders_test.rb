require "test_helper"

# Échéancier (2026-10-20) — les rappels d'échéance : J-7 avant, J+3 après si
# rien n'est arrivé, puis chaque semaine tant que l'argent manque (Weekly
# Academy 2026-12-16), copie à formations@semisto.org.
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
    # Le plan est posé avant sa première échéance : aucune n'est « saisie en retard ».
    travel_to(Time.zone.local(2026, 10, 10, 10)) do
      @plan = PaymentPlan.define!(@participant, [
        { amount_cents: 12_000, due_on: Date.new(2026, 10, 20) },
        { amount_cents: 40_000, due_on: Date.new(2026, 12, 5) },
        { amount_cents: 20_000, due_on: Date.new(2027, 2, 5) }
      ])
    end
    # L'acompte d'octobre est réglé : seules les échéances suivantes sont suivies.
    @plan.payment_installments.first.mark_paid!
    @plan.reload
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

    @plan.payment_installments.second.mark_paid!
    @plan.payment_installments.third.mark_paid!
    assert_no_enqueued_emails { AcademyLifecycleEmailsJob.perform_now(on: Date.new(2027, 1, 29)) }
  end

  test "puis chaque semaine tant que l'échéance manque, jamais deux fois dans la semaine" do
    second = @plan.payment_installments.second
    travel_to(Time.zone.local(2026, 12, 8, 6)) { AcademyLifecycleEmailsJob.perform_now(on: Date.new(2026, 12, 8)) }

    # Le lendemain et jusqu'à J+9 : rien.
    (9..14).each do |day|
      travel_to(Time.zone.local(2026, 12, day, 6)) do
        assert_no_enqueued_emails { AcademyLifecycleEmailsJob.perform_now(on: Date.new(2026, 12, day)) }
      end
    end

    # Une semaine après la première relance : la relance hebdomadaire.
    travel_to(Time.zone.local(2026, 12, 15, 6)) do
      assert_enqueued_email_with AcademyMailer, :installment_reminder, args: [ second, "weekly" ] do
        AcademyLifecycleEmailsJob.perform_now(on: Date.new(2026, 12, 15))
      end
    end
    travel_to(Time.zone.local(2026, 12, 22, 6)) { AcademyLifecycleEmailsJob.perform_now(on: Date.new(2026, 12, 22)) }
    assert_equal %w[installment_overdue installment_weekly installment_weekly],
                 AcademyEmailDelivery.where(payment_installment: second).order(:sent_at).pluck(:kind)

    # Payée : la semaine suivante, plus rien.
    second.mark_paid!
    travel_to(Time.zone.local(2026, 12, 29, 6)) do
      assert_no_enqueued_emails { AcademyLifecycleEmailsJob.perform_now(on: Date.new(2026, 12, 29)) }
    end
  end

  test "le suivi dit où en est le retard : montant, relances, prochaine" do
    travel_to(Time.zone.local(2026, 12, 8, 6)) { AcademyLifecycleEmailsJob.perform_now(on: Date.new(2026, 12, 8)) }
    @plan.reload
    summary = Academio::InstallmentFollowUp.summary(@plan, today: Date.new(2026, 12, 10))
    assert_equal 40_000, summary[:en_retard_cents]
    assert_equal 5, summary[:jours]
    assert_equal 1, summary[:relances]
    assert_equal "2026-12-08", summary[:derniere_relance]
    assert_equal "2026-12-15", summary[:prochaine_relance]
    assert_not summary[:relance_coupee]
    assert_nil Academio::InstallmentFollowUp.summary(@plan, today: Date.new(2026, 12, 5))
  end

  test "une échéance saisie déjà en retard attend une semaine avant sa première relance" do
    late = nil
    travel_to(Time.zone.local(2026, 12, 10, 9)) do
      late = PaymentPlan.define!(@participant, [ { amount_cents: 40_000, due_on: Date.new(2026, 11, 1) } ]).payment_installments.first
    end
    assert_equal Date.new(2026, 12, 17), Academio::InstallmentFollowUp.new(late, today: Date.new(2026, 12, 10)).next_on
    travel_to(Time.zone.local(2026, 12, 11, 6)) do
      assert_no_enqueued_emails { AcademyLifecycleEmailsJob.perform_now(on: Date.new(2026, 12, 11)) }
    end
  end

  test "la relance hebdomadaire dit que l'échéance est toujours attendue, et le virement qui se croise" do
    mail = AcademyMailer.installment_reminder(@plan.payment_installments.second, "weekly")
    assert_includes mail.subject, "Toujours en attente"
    body = mail.html_part.body.to_s
    assert_includes body, "pas encore reçu"
    assert_includes body, "sans doute croisé avec ton paiement"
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

  test "l'échéancier envoyé à la main liste les échéances et le lien de la première encore due" do
    mail = AcademyMailer.payment_plan(@plan)
    assert_equal [ "formations@semisto.org" ], mail.cc
    body = mail.html_part.body.to_s
    assert_includes body, "5 février 2027"
    assert_includes body, "/pay/#{@plan.payment_installments.second.payment.pay_token}"
  end
end
