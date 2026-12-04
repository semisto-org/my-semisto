require "test_helper"

# 2026-11-27 (Michael) — l'INSCRIPTION PUBLIQUE à un événement : ouvrir le
# formulaire, le configurer (champs personnalisés, remerciement), s'inscrire
# sans compte, voir la liste et copier les e-mails, se désinscrire.
class EventRegistrationsTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    travel_to Time.zone.parse("2026-11-20 10:00")
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Chantiers", kind: "circle", creator: @user, access: "all_access")
    @project.project_memberships.create!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: Time.zone.parse("2026-12-05 09:30"),
                                                                  ends_at: Time.zone.parse("2026-12-05 16:00"),
                                                                  location: "Rue du Bois 1, 5530 Yvoir"),
                                    title: "Chantier participatif")
    @entry = @recording.recordable
  end

  def open_form!
    post schedule_entry_registration_form_path(@recording)
    @entry.reload.registration_form
  end

  test "le ··· propose d'ouvrir les inscriptions, puis de configurer le formulaire" do
    get schedule_entry_path(@recording)
    assert_select "[data-testid=event-registration-open]", 1
    assert_select "[data-testid=event-registrations]", 0

    form = open_form!
    assert form.enabled?
    assert_redirected_to "/app/events/#{@recording.id}/registration-form?hub=#{@recording.bucket.hub_id}"

    get schedule_entry_path(@recording)
    assert_select "[data-testid=event-registration-configure][href=?]", "/app/events/#{@recording.id}/registration-form?hub=#{@recording.bucket.hub_id}", 1
    assert_select "[data-testid=event-registrations-configure][href=?]", "/app/events/#{@recording.id}/registration-form?hub=#{@recording.bucket.hub_id}", 1
    assert_select "[data-testid=event-registrations]", 1
    assert_select "[data-testid=event-registrations-public-link]", text: public_event_registration_url(form.token)
  end

  test "l'éditeur enregistre titre, champs personnalisés dans l'ordre, et remerciement" do
    open_form!
    get edit_schedule_entry_registration_form_path(@recording)
    assert_response :success
    assert_select "[data-testid=form-builder-palette] button", EventRegistrationForm::KINDS.size

    patch schedule_entry_registration_form_path(@recording), params: {
      event_registration_form: {
        title: "Plantons ensemble", description: "<p>Une journée au grand air</p>", phone_requirement: "required",
        enabled: "1", thank_you_title: "Bienvenue dans l'équipe !", thank_you_message: "<p>À très vite</p>",
        fields: {
          "f_bbbbbbbb" => { id: "f_bbbbbbbb", position: "1", kind: "single_choice", label: "Repas", options: "Végé\nOmni\n", required: "1" },
          "f_aaaaaaaa" => { id: "f_aaaaaaaa", position: "0", kind: "short_text", label: "D'où viens-tu ?", required: "0" }
        }
      }
    }
    assert_redirected_to schedule_entry_path(@recording, anchor: "inscriptions")
    form = @entry.reload.registration_form
    assert_equal "Plantons ensemble", form.title
    assert form.phone_required?
    assert_equal [ "D'où viens-tu ?", "Repas" ], form.fields.map { |f| f["label"] }
    assert_equal %w[Végé Omni], form.fields.last["options"]
    assert form.fields.last["required"]
  end

  test "un champ à choix sans option est refusé" do
    open_form!
    patch schedule_entry_registration_form_path(@recording), params: {
      event_registration_form: { title: "X", fields: { "f_cccccccc" => { id: "f_cccccccc", position: "0", kind: "dropdown", label: "Taille" } } }
    }
    assert_response :unprocessable_entity
    assert_select "[data-testid=flash]", /Taille/
  end

  test "inscription publique : formulaire, champs, e-mail de confirmation et page de remerciement" do
    form = open_form!
    form.update!(title: "Plantons ensemble", thank_you_title: "Bienvenue dans l'équipe !",
                 fields: [ { "id" => "f_repas123", "kind" => "single_choice", "label" => "Repas", "help" => "", "required" => true, "options" => %w[Végé Omni] } ])
    sign_out

    get public_event_registration_path(form.token)
    assert_response :success
    assert_select "[data-testid=event-registration-title]", "Plantons ensemble"
    assert_select "[data-testid=event-registration-where]", /Yvoir/
    assert_select "[data-testid=event-registration-field]", 1

    # Question obligatoire non répondue : refusé, et le formulaire se rouvre.
    post public_event_registration_path(form.token), params: { event_registration: { first_name: "Marie", last_name: "Curie", email: "marie@example.org" } }
    assert_response :unprocessable_entity
    assert_select "[data-testid=flash]", /Repas/

    assert_enqueued_emails 1 do
      post public_event_registration_path(form.token), params: {
        event_registration: { first_name: "Marie", last_name: "Curie", email: "Marie@Example.org", phone: "0470 00 00 00" },
        answers: { "f_repas123" => "Végé" }
      }
    end
    reg = form.registrations.last
    assert_redirected_to public_event_registration_thanks_path(form.token, r: reg.token)
    assert_equal "marie@example.org", reg.email
    assert_equal({ "f_repas123" => "Végé" }, reg.answers)

    follow_redirect!
    assert_select "[data-testid=event-registration-thanks-title]", /Bienvenue dans l'équipe/

    # La même adresse ne s'inscrit pas deux fois.
    post public_event_registration_path(form.token), params: {
      event_registration: { first_name: "Marie", last_name: "Curie", email: "marie@example.org" }, answers: { "f_repas123" => "Omni" }
    }
    assert_response :unprocessable_entity
    assert_equal 1, form.registrations.count
  end

  test "le pot de miel n'inscrit personne" do
    form = open_form!
    sign_out
    post public_event_registration_path(form.token), params: {
      event_registration: { first_name: "Bot", last_name: "Bot", email: "bot@example.org" }, website: "http://spam"
    }
    assert_equal 0, form.registrations.count
  end

  test "formulaire fermé, événement annulé ou passé : page « inscriptions fermées »" do
    form = open_form!
    form.update!(enabled: false)
    sign_out
    get public_event_registration_path(form.token)
    assert_select "[data-testid=event-registration-closed]", 1

    form.update!(enabled: true)
    travel_to Time.zone.parse("2026-12-06 10:00")
    get public_event_registration_path(form.token)
    assert_select "[data-testid=event-registration-closed]", /déjà eu lieu/
  end

  test "un jeton inconnu répond 404" do
    get public_event_registration_path("nope")
    assert_response :not_found
  end

  test "la fiche liste les inscrit·es et copie toutes les adresses, séparées par des virgules" do
    form = open_form!
    form.registrations.create!(first_name: "Marie", last_name: "Curie", email: "marie@example.org")
    form.registrations.create!(first_name: "Paul", last_name: "Lambert", email: "paul@example.org")
    gone = form.registrations.create!(first_name: "Léa", last_name: "Absente", email: "lea@example.org")
    gone.cancel!

    get schedule_entry_path(@recording)
    assert_select "[data-testid=event-registration-row]", 2
    assert_select "[data-testid=event-registrations-count]", "2"
    assert_select "[data-testid=event-registrations-emails][value=?]", "marie@example.org, paul@example.org"
    assert_select "[data-testid=event-registrations-cancelled]", /1 désinscription/
  end

  test "l'équipe désinscrit quelqu'un, et la bascule ferme puis rouvre" do
    form = open_form!
    reg = form.registrations.create!(first_name: "Marie", last_name: "Curie", email: "marie@example.org")
    delete schedule_entry_registration_path(@recording, reg)
    assert reg.reload.cancelled?

    patch schedule_entry_registration_form_path(@recording, enabled: false)
    refute form.reload.enabled?
    patch schedule_entry_registration_form_path(@recording, enabled: true)
    assert form.reload.enabled?
  end

  test "se désinscrire depuis le lien de l'e-mail : GET demande, POST désinscrit" do
    form = open_form!
    reg = form.registrations.create!(first_name: "Marie", last_name: "Curie", email: "marie@example.org")
    sign_out

    get public_event_unregistration_path(reg.token)
    assert_select "[data-testid=event-unregistration-confirm]", 1
    refute reg.reload.cancelled?

    post public_event_unregistration_path(reg.token)
    assert reg.reload.cancelled?
    assert_select "[data-testid=event-unregistration-done]", 1

    # L'adresse est libérée : la personne peut se réinscrire.
    assert form.registrations.create(first_name: "Marie", last_name: "Curie", email: "marie@example.org").persisted?
  end

  test "l'agenda .ics de la page de remerciement" do
    form = open_form!
    sign_out
    get public_event_registration_calendar_path(form.token)
    assert_response :success
    assert_includes response.body, "BEGIN:VCALENDAR"
  end
end
