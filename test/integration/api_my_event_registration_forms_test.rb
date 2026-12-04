require "test_helper"

# v2 : l'éditeur du formulaire d'inscription publique
# (`/app/events/:id/registration-form`, `GET`/`PATCH /api/v1/my/events/:id/registration_form/editor`).
# Ce banc gèle ce qu'il lit (le formulaire, ou ses valeurs par défaut), ce
# qu'il écrit (champs remplacés dans l'ordre, ids gardés, textes riches
# assainis), les refus portés par un bloc, et la garde : un lecteur du projet,
# un autre hub (404), la prise d'identité (403).
class ApiMyEventRegistrationFormsTest < ActionDispatch::IntegrationTest
  ECRIRE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @moi = users(:one)
    @hub = hubs(:wallonie)
    @projet = Project.create!(hub: @hub, name: "Chantiers", kind: "circle", creator: @moi, access: "invite_only")
    @projet.project_memberships.create!(user: @moi)
    agenda = @projet.install_tool!(kind: "schedule", name: "Agenda", creator: @moi).root_recording
    @event = Recording.compose!(bucket: @projet, creator: @moi, parent: agenda,
      recordable: ScheduleEntry.new(starts_at: 10.days.from_now.change(hour: 9)), title: "Chantier participatif")
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def chemin = "/api/v1/my/events/#{@event.id}/registration_form/editor"
  def ecrire(corps) = patch(chemin, params: corps, as: :json, headers: ECRIRE.merge("X-Hub-Id" => @hub.id.to_s))

  test "sans formulaire : les valeurs par défaut, les types de champ et les textes d'exemple" do
    get chemin
    assert_response :success
    f = json["registration_form"]
    refute f["persisted"]
    assert_nil f["preview_url"]
    assert f["enabled"]
    assert_equal "optional", f["phone_requirement"]
    assert_equal [], f["fields"]
    assert_equal EventRegistrationForm::KINDS, f["kinds"].map { _1["value"] }
    assert_equal({ "value" => "dropdown", "label" => "Liste déroulante", "choice" => true }, f["kinds"].find { _1["value"] == "dropdown" })
    assert_equal "Chantier participatif", f.dig("placeholders", "title")
    assert_equal "Je m'inscris", f.dig("placeholders", "submit_label")
    refute EventRegistrationForm.exists?(schedule_entry_id: @event.recordable_id), "lire ne crée rien"
  end

  test "enregistrer : crée le formulaire, champs dans l'ordre, textes compactés, riche assaini" do
    ecrire(title: "  Plantons   ensemble ", description: "<p>Le programme<script>alert(1)</script></p>",
           phone_requirement: "required", submit_label: "Je viens", enabled: true,
           fields: [ { kind: "dropdown", label: "Repas", options: [ "Végé", "Omni" ], required: true },
                     { kind: "long_text", label: "Un mot", help: "Facultatif" } ],
           thank_you_title: "Merci !", thank_you_message: "<p>À bientôt</p>", practical_info: "<p>Des bottes</p>")
    assert_response :success
    assert_equal "Formulaire d'inscription enregistré.", json["notice"]
    form = @event.recordable.reload.registration_form
    assert_equal "Plantons ensemble", form.title
    assert_equal "required", form.phone_requirement
    assert_equal [ "Repas", "Un mot" ], form.fields.map { _1["label"] }
    assert_equal %w[Végé Omni], form.fields.first["options"]
    assert form.fields.first["required"]
    f = json["registration_form"]
    assert f["persisted"]
    assert_match %r{/events/#{form.token}/register\z}, f["preview_url"]
    assert_includes f["description_html"], "Le programme"
    assert_not_includes f["description_html"], "<script"
    assert_includes f["practical_info_html"], "Des bottes"

    # Réordonner en gardant l'id : les réponses restent rattachées.
    ids = form.fields.map { _1["id"] }
    ecrire(fields: [ { id: ids[1], kind: "long_text", label: "Un mot" }, { id: ids[0], kind: "dropdown", label: "Repas", options: "Végé\nOmni" } ])
    assert_response :success
    assert_equal [ ids[1], ids[0] ], form.reload.fields.map { _1["id"] }
    assert_equal %w[Végé Omni], form.fields.last["options"]
  end

  test "deux champs envoyés avec le même id : le second en reçoit un neuf" do
    ecrire(fields: [ { id: "f_double01", kind: "short_text", label: "Un" }, { id: "f_double01", kind: "short_text", label: "Deux" } ])
    assert_response :success
    ids = @event.recordable.reload.registration_form.fields.map { _1["id"] }
    assert_equal "f_double01", ids.first
    assert_equal 2, ids.uniq.size
  end

  test "un bloc sans question, ou un choix sans option : 422 porté par le bloc, rien n'est enregistré" do
    ecrire(fields: [ { kind: "short_text", label: "Ok" }, { kind: "single_choice", label: "", options: [] } ])
    assert_response :unprocessable_content
    assert_equal "invalid", json.dig("error", "code")
    assert_equal [ [ 1, "label" ], [ 1, "options" ] ], json.dig("error", "fields").map { [ _1["index"], _1["attribute"] ] }
    assert_nil @event.recordable.reload.registration_form
  end

  test "un lecteur du projet, un autre hub : 404 ; un jeton sans projecto : 403" do
    lecteur = users(:two)
    refute @projet.writable_by?(lecteur)
    assert Recording.openable_by(lecteur, @hub).exists?(@event.id)
    sign_in_as lecteur
    post switch_hub_path(@hub)
    get chemin
    assert_response :not_found
    ecrire(title: "Pirate")
    assert_response :not_found
    assert_nil @event.recordable.reload.registration_form

    sign_in_as @moi
    get chemin, headers: { "X-Hub-Id" => hubs(:catalunya).id.to_s }
    assert_response :not_found

    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "fin", scopes: [ "financio" ])
    get chemin, headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    assert_response :forbidden
  end

  test "en prise d'identité : l'éditeur se lit, rien ne s'enregistre" do
    admin = User.create!(email_address: "admin.exemple@exemple.org", password: "password", superadmin: true)
    Membership.create!(user: admin, hub: @hub, role: "admin")
    sign_in_as admin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @moi.id, hub_id: @hub.id }
    get chemin
    assert_response :success
    ecrire(title: "Au nom de")
    assert_response :forbidden
    assert_equal "impersonation_refused", json.dig("error", "code")
    assert_nil @event.recordable.reload.registration_form
  end

  test "l'OpenAPI décrit l'éditeur" do
    paths = OpenapiGenerator.call["paths"]
    assert paths.dig("/my/events/{id}/registration_form/editor", "get")
    assert paths.dig("/my/events/{id}/registration_form/editor", "patch")
  end
end
