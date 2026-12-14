require "test_helper"

# v2 : les inscriptions publiques d'un événement, côté équipe
# (`/app/events/:id/registrations`, `GET /api/v1/my/events/:id/registrations`).
# Ce banc gèle ce que lit l'écran (la parité de la section et du pointage v1),
# ses gestes (pointer, désinscrire, remercier, ouvrir, fermer), et ses gardes :
# un événement qui ne s'ouvre pas dans le hub (404), la prise d'identité (403),
# le remerciement réservé à l'écran et cadencé (403 screen_only, 429).
class ApiMyEventRegistrationsTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  ECRIRE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @moi = users(:one)
    @hub = hubs(:wallonie)
    @projet = Project.create!(hub: @hub, name: "Chantiers", kind: "circle", creator: @moi, access: "invite_only")
    @projet.project_memberships.create!(user: @moi)
    agenda = @projet.install_tool!(kind: "schedule", name: "Agenda", creator: @moi).root_recording
    @event = Recording.compose!(bucket: @projet, creator: @moi, parent: agenda,
      recordable: ScheduleEntry.new(starts_at: 10.days.from_now.change(hour: 9)), title: "Chantier participatif")
    @form = @event.recordable.create_registration_form!(enabled: true, phone_requirement: "optional",
      fields: [ { "id" => "f_repas01", "kind" => "dropdown", "label" => "Repas", "help" => "", "required" => false, "options" => %w[Végé Omni] } ])
    @alice = @form.registrations.create!(first_name: "Alice", last_name: "Exemple", email: "alice@exemple.org", phone: "0400 00 00 01", answers: { "f_repas01" => "Végé" })
    @bruno = @form.registrations.create!(first_name: "Bruno", last_name: "Fictif", email: "bruno@exemple.org")
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def chemin(suffixe = "") = "/api/v1/my/events/#{@event.id}#{suffixe}"

  def ecrire(methode, suffixe, corps = {}, headers: {})
    send(methode, chemin(suffixe), params: corps, as: :json, headers: ECRIRE.merge("X-Hub-Id" => @hub.id.to_s).merge(headers))
  end

  test "la page : le formulaire, le lien public, les inscrit·es avec leurs réponses, les désinscriptions et les compteurs" do
    @form.registrations.create!(first_name: "Chloé", last_name: "Partie", email: "chloe@exemple.org").cancel!
    get chemin("/registrations")
    assert_response :success
    e = json["event_registrations"]
    assert_equal "Chantier participatif", e.dig("event", "title")
    assert e.dig("form", "open")
    assert e.dig("form", "can_toggle")
    assert_equal "Inscriptions ouvertes", e.dig("form", "status_label")
    assert_match %r{/events/#{@form.token}/register\z}, e.dig("form", "public_url")
    assert_equal "/app/events/#{@event.id}/registration-form?hub=#{@hub.id}", e.dig("form", "edit_url")
    assert_equal [ "Alice Exemple", "Bruno Fictif" ], e["registrations"].map { _1["full_name"] }
    assert_equal [ { "field_id" => "f_repas01", "label" => "Repas", "text" => "Végé" } ], e["registrations"].first["answers"]
    assert_equal "0400 00 00 01", e["registrations"].first["phone"]
    assert_equal [ "Chloé Partie" ], e["cancelled"].map { _1["full_name"] }
    assert_equal "alice@exemple.org, bruno@exemple.org", e["emails"]
    assert_equal({ "total" => 2, "present" => 0, "excused" => 0, "to_thank" => 0 }, e["counts"])
    assert_equal "Merci : Chantier participatif", e.dig("thanks", "default_subject")
  end

  test "le téléphone saisi reste montré quand le formulaire ne le demande plus (comme le pointage v1)" do
    @form.update!(phone_requirement: "hidden")
    get chemin("/registrations")
    assert_equal "0400 00 00 01", json.dig("event_registrations", "registrations", 0, "phone")
    assert_nil json.dig("event_registrations", "registrations", 1, "phone")
  end

  test "sans formulaire : can_open, puis l'ouvrir ; pas sur un événement annulé" do
    @form.destroy!
    get chemin("/registrations")
    assert_nil json.dig("event_registrations", "form")
    assert json.dig("event_registrations", "can_open")

    ecrire(:post, "/registration_form")
    assert_response :success
    assert json.dig("event_registrations", "form", "open")
    assert_equal "Les inscriptions publiques sont ouvertes.", json["notice"]

    EventRegistrationForm.where(schedule_entry_id: @event.recordable_id).destroy_all
    @event.recordable.update_columns(cancelled_at: Time.current)
    ecrire(:post, "/registration_form")
    assert_response :unprocessable_content
    assert_equal "event_cancelled", json.dig("error", "code")
  end

  test "fermer puis rouvrir, avec la valeur voulue" do
    ecrire(:patch, "/registration_form", { enabled: false })
    assert_response :success
    refute @form.reload.enabled?
    assert_equal "Inscriptions fermées", json.dig("event_registrations", "form", "status_label")
    ecrire(:patch, "/registration_form", { enabled: false })
    refute @form.reload.enabled?
    ecrire(:patch, "/registration_form", { enabled: true })
    assert @form.reload.enabled?
  end

  test "pointer : présent·e, excusé·e, absent·e ; une valeur inconnue est refusée" do
    ecrire(:patch, "/registrations/#{@alice.id}/attendance", { status: "present" })
    assert_response :success
    assert @alice.reload.checked_in?
    assert_equal 1, json.dig("event_registrations", "counts", "present")
    assert json.dig("event_registrations", "registrations", 0, "checked_in_label").present?
    ecrire(:patch, "/registrations/#{@alice.id}/attendance", { status: "excused" })
    assert @alice.reload.excused?
    refute @alice.checked_in?
    # L'état « excusé·e » et son compte : ce que la page de pointage v1 disait (« Excusé·e », « · 1 excusé·e »).
    assert_equal "excused", json.dig("event_registrations", "registrations", 0, "attendance")
    assert_equal 1, json.dig("event_registrations", "counts", "excused")
    assert_equal 0, json.dig("event_registrations", "counts", "present")
    ecrire(:patch, "/registrations/#{@alice.id}/attendance", { status: "ailleurs" })
    assert_response :unprocessable_content
    assert_equal "invalid_attendance", json.dig("error", "code")
    ecrire(:patch, "/registrations/#{@alice.id}/attendance", { status: "absent" })
    assert_equal "absent", @alice.reload.attendance
  end

  test "désinscrire : la trace reste, l'inscription passe aux désinscriptions" do
    ecrire(:delete, "/registrations/#{@bruno.id}")
    assert_response :success
    assert @bruno.reload.cancelled?
    assert_equal "Bruno Fictif est désinscrit·e.", json["notice"]
    assert_equal [ "Bruno Fictif" ], json.dig("event_registrations", "cancelled").map { _1["full_name"] }
    ecrire(:patch, "/registrations/#{@bruno.id}/attendance", { status: "present" })
    assert_response :not_found
  end

  test "remercier : les présent·es et excusé·es, une seule fois, objet compacté" do
    @alice.set_attendance!("present")
    @bruno.set_attendance!("excused")
    assert_enqueued_emails 2 do
      ecrire(:post, "/registrations/thank", { subject: "  Merci   à vous ", body: "Le texte." })
    end
    assert_response :success
    assert_equal "Message de remerciement envoyé à 2 personnes.", json["notice"]
    perform_enqueued_jobs
    assert_equal [ "Merci à vous" ], ActionMailer::Base.deliveries.last(2).map(&:subject).uniq
    assert @alice.reload.thanked_at

    ecrire(:post, "/registrations/thank", { subject: "Encore", body: "Le texte." })
    assert_response :unprocessable_content
    assert_equal "nobody_to_thank", json.dig("error", "code")

    ecrire(:post, "/registrations/thank", { subject: " ", body: "Le texte." })
    assert_response :unprocessable_content
    assert_equal "thanks_missing", json.dig("error", "code")
    assert_equal({ "subject" => true, "body" => false }, json.dig("error", "fields"))
  end

  test "remercier est un geste de l'écran : un jeton Bearer lit la page mais reçoit 403 screen_only" do
    @alice.set_attendance!("present")
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "cli", scopes: [ "projecto" ])
    bearer = { "Authorization" => "Bearer #{jeton.raw_token}" }
    get chemin("/registrations"), headers: bearer
    assert_response :success
    assert_no_enqueued_emails do
      post chemin("/registrations/thank"), params: { subject: "Merci", body: "Texte" }, headers: bearer
    end
    assert_response :forbidden
    assert_equal "screen_only", json.dig("error", "code")
  end

  test "remercier est cadencé : 10 envois par heure, puis 429 en français" do
    MySemisto::CarpoolingParticipants::Cadence.backend = ActiveSupport::Cache::MemoryStore.new
    10.times { ecrire(:post, "/registrations/thank", { subject: "Merci", body: "" }) }
    ecrire(:post, "/registrations/thank", { subject: "Merci", body: "Texte" })
    assert_response :too_many_requests
    assert_equal [ "rate_limited", "Trop d'envois en peu de temps. Réessaie dans une heure." ], json["error"].values_at("code", "message")
  ensure
    MySemisto::CarpoolingParticipants::Cadence.backend = nil
  end

  test "CSV : l'export de la v1, 404 sans formulaire" do
    get chemin("/registrations/export"), headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert_equal "text/csv; charset=utf-8", response.media_type + "; charset=utf-8"
    assert_includes response.body, "alice@exemple.org"
    assert_includes response.body, "Repas"
    @form.destroy!
    get chemin("/registrations/export")
    assert_response :not_found
  end

  test "en prise d'identité : la page se lit, aucun geste" do
    admin = User.create!(email_address: "admin.exemple@exemple.org", password: "password", superadmin: true)
    Membership.create!(user: admin, hub: @hub, role: "admin")
    sign_in_as admin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @moi.id, hub_id: @hub.id }

    get chemin("/registrations")
    assert_response :success
    assert json.dig("event_registrations", "impersonation")
    ecrire(:patch, "/registrations/#{@alice.id}/attendance", { status: "present" })
    assert_response :forbidden
    assert_equal "impersonation_refused", json.dig("error", "code")
    refute @alice.reload.checked_in?
    ecrire(:delete, "/registrations/#{@alice.id}")
    assert_response :forbidden
    ecrire(:patch, "/registration_form", { enabled: false })
    assert_response :forbidden
    assert @form.reload.enabled?
  end

  test "la garde de la v1 : un événement que je ne peux pas ouvrir, ou d'un autre hub, répond 404" do
    autre = users(:two)
    autre.memberships.find_by!(hub: @hub).update!(projects_access: "own")
    sign_in_as autre
    post switch_hub_path(@hub)
    get chemin("/registrations")
    assert_response :not_found
    ecrire(:patch, "/registration_form", { enabled: false })
    assert_response :not_found
    assert @form.reload.enabled?

    sign_in_as @moi
    get chemin("/registrations"), headers: { "X-Hub-Id" => hubs(:catalunya).id.to_s }
    assert_response :not_found
  end

  test "un membre du hub qui ne fait que LIRE le projet (invite_only) : 404 sur la page, l'export et chaque geste" do
    lecteur = users(:two)
    assert lecteur.memberships.exists?(hub: @hub)
    refute @projet.writable_by?(lecteur)
    assert Recording.openable_by(lecteur, @hub).exists?(@event.id), "le banc suppose un projet lisible"
    sign_in_as lecteur
    post switch_hub_path(@hub)
    get chemin("/registrations")
    assert_response :not_found
    get chemin("/registrations/export")
    assert_response :not_found
    ecrire(:patch, "/registrations/#{@alice.id}/attendance", { status: "present" })
    assert_response :not_found
    ecrire(:delete, "/registrations/#{@alice.id}")
    assert_response :not_found
    ecrire(:post, "/registrations/thank", { subject: "Merci", body: "Texte" })
    assert_response :not_found
    ecrire(:patch, "/registration_form", { enabled: false })
    assert_response :not_found
    ecrire(:post, "/registration_form")
    assert_response :not_found
    refute @alice.reload.checked_in?
    refute @alice.cancelled?
    assert @form.reload.enabled?
  end

  test "un jeton sans projecto est refusé" do
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "fin", scopes: [ "financio" ])
    get chemin("/registrations"), headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", json.dig("error", "code")
  end

  test "l'OpenAPI décrit chaque porte de l'écran" do
    paths = OpenapiGenerator.call["paths"]
    { "/my/events/{id}/registrations" => %w[get], "/my/events/{id}/registrations/export" => %w[get],
      "/my/events/{id}/registrations/{registration_id}/attendance" => %w[patch],
      "/my/events/{id}/registrations/{registration_id}" => %w[delete], "/my/events/{id}/registrations/thank" => %w[post],
      "/my/events/{id}/registration_form" => %w[post patch] }.each do |chemin, verbes|
      verbes.each { |v| assert paths.dig(chemin, v), "#{v.upcase} #{chemin} absent de l'OpenAPI" }
    end
  end
end
