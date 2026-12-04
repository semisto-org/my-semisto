require "test_helper"

# 2026-11-27 (Michael) — après l'inscription : le rappel de la veille, le
# pointage du jour J, l'export CSV et le remerciement aux présent·es.
class EventRegistrationCheckInTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    travel_to Time.zone.parse("2026-12-04 10:00")
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Chantiers", kind: "circle", creator: @user, access: "all_access")
    @project.project_memberships.create!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: Time.zone.parse("2026-12-05 09:30"),
                                                                  location: "Rue du Bois 1, 5530 Yvoir"),
                                    title: "Chantier participatif")
    @form = @recording.recordable.create_registration_form!(enabled: true,
      fields: [ { "id" => "f_repas123", "kind" => "single_choice", "label" => "Repas", "help" => "", "required" => false, "options" => %w[Végé Omni] } ])
    @marie = @form.registrations.create!(first_name: "Marie", last_name: "Curie", email: "marie@example.org", answers: { "f_repas123" => "Végé" })
    @paul = @form.registrations.create!(first_name: "Paul", last_name: "Lambert", email: "paul@example.org")
  end

  test "le rappel part la veille, une seule fois, et pas aux désinscrit·es" do
    gone = @form.registrations.create!(first_name: "Léa", last_name: "X", email: "lea@example.org")
    gone.cancel!
    assert_emails 2 do
      EventRegistrationReminderJob.perform_now
    end
    assert @marie.reload.reminder_sent_at
    mail = ActionMailer::Base.deliveries.last
    assert_equal "C'est demain : Chantier participatif", mail.subject
    assert_includes mail.html_part.body.to_s, "waze.com"
    assert_emails 0 do
      EventRegistrationReminderJob.perform_now
    end
  end

  test "pas de rappel pour un événement qui n'est pas demain, ni annulé" do
    assert_emails 0 do
      EventRegistrationReminderJob.perform_now(Time.zone.parse("2026-12-02 10:00"))
    end
    @recording.recordable.cancel!(@user)
    assert_emails 0 do
      EventRegistrationReminderJob.perform_now
    end
  end

  test "la page de pointage liste les inscrit·es et pointe une présence" do
    get schedule_entry_registrations_path(@recording)
    assert_response :success
    assert_select "[data-testid=check-in-row]", 2

    patch check_in_schedule_entry_registration_path(@recording, @marie, present: true), as: :turbo_stream
    assert_response :success
    assert @marie.reload.checked_in?
    # Rejouer le même geste ne défait rien.
    patch check_in_schedule_entry_registration_path(@recording, @marie, present: true), as: :turbo_stream
    assert @marie.reload.checked_in?
    patch check_in_schedule_entry_registration_path(@recording, @marie, present: false)
    refute @marie.reload.checked_in?
  end

  test "l'export CSV porte les réponses et la présence" do
    @marie.update!(checked_in_at: Time.current)
    get schedule_entry_registrations_path(@recording, format: :csv)
    assert_response :success
    lignes = response.body.delete_prefix("﻿").lines.map(&:chomp)
    assert_equal "Prénom;Nom;E-mail;Téléphone;Repas;Inscrit·e le;Présent·e", lignes.first
    assert(lignes.any? { |l| l.start_with?("Marie;Curie;marie@example.org;;Végé;") && l.end_with?(";Oui") })
  end

  test "le remerciement part aux seul·es présent·es, une seule fois" do
    @marie.update!(checked_in_at: Time.current)
    perform_enqueued_jobs do
      post thank_schedule_entry_registrations_path(@recording), params: { subject: "Merci !", body: "Quelle journée." }
    end
    assert_redirected_to schedule_entry_registrations_path(@recording)
    assert @marie.reload.thanked_at
    assert_nil @paul.reload.thanked_at
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ "marie@example.org" ], mail.to
    assert_includes mail.text_part.body.to_s, "Quelle journée."

    assert_no_enqueued_emails do
      post thank_schedule_entry_registrations_path(@recording), params: { subject: "Merci !", body: "Encore" }
    end
  end

  test "un·e excusé·e : absent·e mais prévenu·e, remercié·e comme les présent·es" do
    patch check_in_schedule_entry_registration_path(@recording, @paul, status: "excused"), as: :turbo_stream
    assert_response :success
    assert @paul.reload.excused?
    refute @paul.checked_in?
    assert_equal "excused", @paul.attendance

    get schedule_entry_registrations_path(@recording)
    assert_select "[data-testid=check-in-row][data-attendance=excused] [data-testid=check-in-status]", text: "Excusé·e"
    assert_select "[data-testid=check-in-excused]", text: "· 1 excusé·e"

    # Pointer présent efface l'excuse, et inversement.
    patch check_in_schedule_entry_registration_path(@recording, @paul, status: "present"), as: :turbo_stream
    assert @paul.reload.checked_in?
    refute @paul.excused?
    patch check_in_schedule_entry_registration_path(@recording, @paul, status: "excused"), as: :turbo_stream
    refute @paul.reload.checked_in?

    patch check_in_schedule_entry_registration_path(@recording, @paul, status: "nimporte"), as: :turbo_stream
    assert_response :unprocessable_entity

    @marie.update!(checked_in_at: Time.current)
    get schedule_entry_registrations_path(@recording, format: :csv)
    assert(response.body.lines.any? { |l| l.start_with?("Paul;") && l.chomp.end_with?(";Excusé·e") })

    perform_enqueued_jobs do
      post thank_schedule_entry_registrations_path(@recording), params: { subject: "Merci !", body: "Quelle journée." }
    end
    assert @paul.reload.thanked_at
    assert @marie.reload.thanked_at
    assert(ActionMailer::Base.deliveries.any? { |m| m.to == [ @paul.email ] })
  end

  test "la fiche propose le pointage et l'export" do
    get schedule_entry_path(@recording)
    assert_select "[data-testid=event-registrations-check-in][href=?]", "/app/events/#{@recording.id}/registrations?hub=#{@recording.bucket.hub_id}", 1
    assert_select "[data-testid=event-registrations-csv]", 1
  end

  test "un membre du hub qui ne fait que LIRE le projet : ni la section, ni le menu, et 404 sur chaque porte" do
    @project.update!(access: "invite_only")
    lecteur = users(:two)
    refute @project.writable_by?(lecteur)
    sign_in_as lecteur
    post switch_hub_path(@hub)
    get schedule_entry_path(@recording)
    assert_response :success
    assert_select "[data-testid=event-registrations]", 0
    assert_select "[data-testid=event-registration-configure]", 0
    assert_no_match "marie@example.org", response.body

    get schedule_entry_registrations_path(@recording)
    assert_response :not_found
    get schedule_entry_registrations_path(@recording, format: :csv)
    assert_response :not_found
    patch check_in_schedule_entry_registration_path(@recording, @marie, status: "present")
    assert_response :not_found
    delete schedule_entry_registration_path(@recording, @marie)
    assert_response :not_found
    post thank_schedule_entry_registrations_path(@recording), params: { subject: "Merci", body: "Texte" }
    assert_response :not_found
    get edit_schedule_entry_registration_form_path(@recording)
    assert_response :not_found
    patch schedule_entry_registration_form_path(@recording, enabled: false)
    assert_response :not_found
    post schedule_entry_registration_form_path(@recording)
    assert_response :not_found
    refute @marie.reload.checked_in?
    refute @marie.cancelled?
    assert @form.reload.enabled?
  end

  test "le CSV neutralise les formules, garde les téléphones « +32 … »" do
    @form.update!(phone_requirement: "optional")
    @form.registrations.create!(first_name: "=HYPERLINK(1)", last_name: "+SUM(A1)", email: "formule@example.org",
                                phone: "+32 470 12 34 56", answers: { "f_repas123" => "Végé" })
    reg = @form.registrations.create!(first_name: "-2+3", last_name: "@cmd", email: "tab@example.org", phone: "+32 2 123 45 67")
    reg.update_columns(answers: { "f_repas123" => "\t=1+1" })
    get schedule_entry_registrations_path(@recording, format: :csv)
    lignes = CSV.parse(response.body.delete_prefix("\uFEFF"), col_sep: ";")
    formule = lignes.find { _1[2] == "formule@example.org" }
    assert_equal [ "'=HYPERLINK(1)", "'+SUM(A1)" ], formule[0, 2]
    assert_equal "+32 470 12 34 56", formule[3]
    tab = lignes.find { _1[2] == "tab@example.org" }
    assert_equal [ "'-2+3", "'@cmd", "+32 2 123 45 67", "'\t=1+1" ], tab.values_at(0, 1, 3, 4)
  end
end
