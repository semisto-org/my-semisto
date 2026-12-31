require "test_helper"

# v2 : l'onglet « Réglages » d'une session (`GET /api/v1/my/academy/sessions/:id/settings`),
# lu comme l'écran v1 `trainings#edit`. Ce que ce banc gèle :
# - la garde de l'écran v1 : membre du projet, jamais un autre hub ni une session
#   fermée, aucun grant academio, outil éteint = 404 ;
# - la matière : champs, listes de choix avec libellés v1, personnes proposées ;
# - les écritures passent par les portes existantes, et « Supprimer la session »
#   (admins, sans inscrit·e) a désormais sa porte d'API, jumelle de l'écran.
class ApiMyAcademySettingsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:two)
    @other_one = users(:one)
    memberships(:one_wallonie).update_column(:role, "member")
    memberships(:two_wallonie).update_column(:role, "member")
    @type = @hub.training_types.create!(name: "Concepteur·rice de forêts comestibles", color: "#EF4444")
    @venue = @hub.training_locations.create!(name: "Les 4 Sources")
    hubs(:catalunya).training_locations.create!(name: "Lleida")
    @fanny = Contact.create!(hub: @hub, kind: "person", first_name: "Fanny", last_name: "Exemple", email: "fanny@exemple.org")
    @fanny.file_in_academy!
    @activity = Project.create!(hub: @hub, name: "CFC 2027", kind: "academy", academy_status: "planned",
                                registration_mode: "closed", creator: @me, access: "invite_only", training_type: @type,
                                starts_on: Date.new(2027, 1, 9), ends_on: Date.new(2027, 1, 10))
    @activity.project_memberships.create!(user: @me)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @me).root_recording
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def read(id = @list.id)
    get "/api/v1/my/academy/sessions/#{id}/settings"
    assert_response :success
    JSON.parse(response.body)["academy_session_settings"]
  end

  def register!
    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Jeanne", last_name: "Exemple", email: "jeanne@exemple.org")
    Recording.compose!(bucket: @activity, creator: @me, parent: @list,
                       recordable: Participant.new(contact_id: contact.id, status: "registered", source: "manual"), title: "Jeanne")
  end

  test "la matière de l'écran v1, et l'onglet Réglages de l'en-tête mène à la v2" do
    r = read
    assert_equal @activity.id, r["project_id"]
    c = r["fields"]
    assert_equal [ "CFC 2027", "2027-01-09", "2027-01-10" ], c.values_at("name", "from", "until")
    assert_equal [ @type.id, nil, "planned", "closed" ], c.values_at("training_type_id", "training_location_id", "academy_status", "registration_mode")
    assert_equal [ "Les 4 Sources" ], r["locations"].map { |l| l["name"] }, "les lieux du hub, et seulement eux"
    assert_includes r["statuses"], { "key" => "published", "label" => "Publiée" }
    assert_equal %w[Ouverte Sur\ invitation Fermée], r["modes"].map { |m| m["label"] }
    assert_equal [ "Fanny EXEMPLE" ], r["offerable_facilitators"].map { |p| p["name"] }
    assert_includes r["offerable_access"].map { |p| p["id"] }, @fanny.id
    assert r["template"]
    assert_equal "/app/academy/sessions/#{@list.id}/pricing", r.dig("price", "edit")
    assert_equal({ "admin" => false, "registrants" => 0, "possible" => false, "days" => 30 }, r["deletion"])
    assert_equal "/app/academy/sessions/#{@list.id}/settings", r.dig("header", "settings")

    get "/api/v1/my/academy/sessions/#{@list.id}"
    assert_equal "/app/academy/sessions/#{@list.id}/settings", JSON.parse(response.body).dig("academy_session", "settings")
  end

  test "les écritures passent par les portes existantes et se relisent" do
    patch "/api/v1/projects/#{@activity.id}/training", headers: ORIGIN, as: :json,
          params: { academy_status: "published", registration_mode: "open", training_location_id: @venue.id,
                    max_participants: 12, documents_sent: true, facilitator_ids: [ @fanny.id ], checklist: "Salle\nRepas" }
    assert_response :success
    patch "/api/v1/projects/#{@activity.id}", headers: ORIGIN, as: :json, params: { name: "CFC printemps 2027", ends_on: "" }
    assert_response :success

    c = read["fields"]
    assert_equal [ "CFC printemps 2027", nil, "published", "open", @venue.id, 12, true, [ @fanny.id ], "Salle\nRepas" ],
                 c.values_at("name", "until", "academy_status", "registration_mode", "training_location_id", "max_participants", "documents_sent", "facilitator_ids", "checklist")
  end

  test "« Supprimer la session » : admins seulement, jamais avec des inscrit·es" do
    patch "/api/v1/projects/#{@activity.id}/training/trash", headers: ORIGIN
    assert_response :forbidden
    assert_equal "admins_only", JSON.parse(response.body).dig("error", "code")

    memberships(:two_wallonie).update!(role: "admin")
    registered = register!
    assert_equal({ "admin" => true, "registrants" => 1, "possible" => false, "days" => 30 }, read["deletion"])
    patch "/api/v1/projects/#{@activity.id}/training/trash", headers: ORIGIN
    assert_response :unprocessable_content
    assert_equal({ "code" => "has_participants", "count" => 1 }, JSON.parse(response.body)["error"])
    assert_not @activity.reload.trashed?

    registered.update!(status: "trashed", trashed_at: Time.current)
    assert read["deletion"]["possible"]
    patch "/api/v1/projects/#{@activity.id}/training/trash", headers: ORIGIN
    assert_response :success
    assert_equal "trashed", @activity.reload.status
    get "/api/v1/my/academy/sessions/#{@list.id}/settings"
    assert_response :not_found
  end

  test "une session fermée, un autre hub, une liste qui n'est pas Academy, un outil éteint : 404" do
    Current.set(session: nil, user: @other_one) do
      closed = Project.create!(hub: @hub, name: "Fermée", kind: "academy", academy_status: "planned", registration_mode: "closed",
                               creator: @other_one, access: "invite_only")
      closed.project_memberships.create!(user: @other_one)
      @closed = closed.install_tool!(kind: "participant_list", name: "P", creator: @other_one).root_recording
      elsewhere = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "academy", academy_status: "planned",
                                 registration_mode: "closed", creator: @other_one, access: "invite_only")
      elsewhere.project_memberships.create!(user: @other_one)
      @elsewhere = elsewhere.install_tool!(kind: "participant_list", name: "P", creator: @other_one).root_recording
      circle = Project.create!(hub: @hub, name: "Cercle", kind: "circle", creator: @other_one)
      circle.project_memberships.create!(user: @other_one)
      circle.project_memberships.create!(user: @me)
      @circle = circle.install_tool!(kind: "participant_list", name: "P", creator: @other_one).root_recording
    end
    [ @closed, @elsewhere, @circle ].each do |l|
      get "/api/v1/my/academy/sessions/#{l.id}/settings"
      assert_response :not_found
    end
    patch "/api/v1/projects/#{@closed.bucket_id}/training/trash", headers: ORIGIN
    assert_response :not_found

    assert_not InterfaceGrant.exists?(user: @me, hub: @hub, interface: "academio")
    read
    @hub.update!(disabled_tools: [ "participant_list" ])
    get "/api/v1/my/academy/sessions/#{@list.id}/settings"
    assert_response :not_found
  end
end
