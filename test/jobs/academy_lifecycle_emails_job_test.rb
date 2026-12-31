require "test_helper"

# Academio — job quotidien : rappel J-7 (+ relance solde), demande de feedback J+1.
class AcademyLifecycleEmailsJobTest < ActiveJob::TestCase
  include ActionMailer::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @user = @hub.users.first
    @type = @hub.training_types.create!(name: "Stage")
    @activity = Project.create!(hub: @hub, name: "Forêt-jardin", kind: "academy",
      registration_mode: "open", academy_status: "confirmed", creator: @user, training_type: @type)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @schedule = @activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    @contact = @hub.contacts.create!(kind: "person", first_name: "Léa", email: "lea@example.com")
    @participant = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: Participant.new(contact: @contact, status: "registered", source: "form")).recordable
  end

  def add_session(starts_at:, ends_at: nil)
    Recording.compose!(bucket: @activity, creator: @user, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, meeting_point: "Parking de la ferme, 9h",
        packing_list: [ "Bottes", "Gourde" ])).recordable
  end

  test "une séance à J-7 déclenche le rappel de séance" do
    add_session(starts_at: (Date.current + 7).to_time.change(hour: 10))
    assert_enqueued_emails 1 do
      AcademyLifecycleEmailsJob.perform_now
    end
  end

  test "J-7 avec un solde en attente déclenche aussi la relance du solde" do
    add_session(starts_at: (Date.current + 7).to_time.change(hour: 10))
    @participant.payments.create!(amount_cents: 5000, status: "pending", kind: "balance")
    assert_enqueued_emails 2 do # rappel + solde
      AcademyLifecycleEmailsJob.perform_now
    end
  end

  test "une séance terminée hier déclenche la demande de retour" do
    add_session(starts_at: (Date.current - 1).to_time.change(hour: 9), ends_at: (Date.current - 1).to_time.change(hour: 17))
    assert_enqueued_emails 1 do
      AcademyLifecycleEmailsJob.perform_now
    end
  end

  # #995 — une activité annulée n'envoie plus rien : ni le rappel de veille de
  # séance, ni la demande de retour de fin de séance. C'est la forme la plus
  # coûteuse du bug — elle sort de l'application et arrive chez le participant.
  test "une activité annulée n'envoie ni rappel de séance ni demande de retour" do
    add_session(starts_at: (Date.current + 7).to_time.change(hour: 10))
    add_session(starts_at: (Date.current - 1).to_time.change(hour: 9), ends_at: (Date.current - 1).to_time.change(hour: 17))
    @activity.update!(academy_status: "cancelled")

    assert_no_enqueued_emails do
      AcademyLifecycleEmailsJob.perform_now
    end

    # Filtrer, pas supprimer : l'annulation levée, les envois repartent.
    @activity.update!(academy_status: "confirmed")
    assert_enqueued_emails 2 do
      AcademyLifecycleEmailsJob.perform_now
    end
  end

  # ISC-1042 (#1161) — une SÉANCE annulée (l'événement, pas l'activité) n'envoie
  # aucun J-x non plus. Même forme coûteuse : l'e-mail sort de l'application et
  # convoque quelqu'un à une journée qui n'aura pas lieu.
  test "une séance annulée n'envoie aucun e-mail de cycle de vie, et reprend au rétablissement" do
    class_session = add_session(starts_at: (Date.current + 7).to_time.change(hour: 10))
    class_session.cancel!(@user)

    assert_no_enqueued_emails do
      AcademyLifecycleEmailsJob.perform_now
    end

    class_session.reinstate!(@user)
    assert_enqueued_emails 1 do
      AcademyLifecycleEmailsJob.perform_now
    end
  end

  test "le type peut couper le rappel" do
    @type.update!(email_settings: { "reminder" => "0", "balance" => "0" })
    add_session(starts_at: (Date.current + 7).to_time.change(hour: 10))
    assert_no_enqueued_emails do
      AcademyLifecycleEmailsJob.perform_now
    end
  end

  # 2026-10-28 — le workflow lancé porte les infos pratiques : pas de second
  # email la même semaine. Non lancé, ou sans email aux participant·es avant la
  # formation, le rappel part comme avant.
  test "un workflow lancé qui écrit aux participant·es avant la formation fait taire le rappel" do
    step = @type.workflow_steps.create!(title: "Infos pratiques", phase: "before", anchor: "first_day",
                                        offset_days: -7, at_time: "09:00", position: 0)
    step.actions.create!(kind: "email", title: "Infos", subject: "Infos", body: "<p>x</p>", recipients: %w[participants])
    add_session(starts_at: (Date.current + 7).to_time.change(hour: 10))

    assert_enqueued_emails 1 do
      AcademyLifecycleEmailsJob.perform_now
    end
    AcademyEmailDelivery.delete_all
    @activity.update_columns(workflow_started_at: Time.current)
    assert_no_enqueued_emails do
      AcademyLifecycleEmailsJob.perform_now
    end
    step.actions.first.update!(recipients: %w[trainers])
    assert_enqueued_emails 1 do
      AcademyLifecycleEmailsJob.perform_now
    end
  end

  test "idempotent : rejouer le job n'envoie pas de doublon" do
    add_session(starts_at: (Date.current + 7).to_time.change(hour: 10))
    assert_enqueued_emails 1 do
      AcademyLifecycleEmailsJob.perform_now
    end
    assert_no_enqueued_emails do
      AcademyLifecycleEmailsJob.perform_now # deuxième passage
    end
  end

  test "les participants annulés sont ignorés" do
    @participant.update!(status: "cancelled")
    add_session(starts_at: (Date.current + 7).to_time.change(hour: 10))
    assert_no_enqueued_emails do
      AcademyLifecycleEmailsJob.perform_now
    end
  end
end
