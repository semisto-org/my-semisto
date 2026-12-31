require "test_helper"

# v2 : l'onglet « Réglages » d'une session (`GET /api/v1/my/academy/sessions/:id/settings`),
# lu comme l'écran v1 `trainings#edit`. Ce que ce banc gèle :
# - la garde de l'écran v1 : membre du projet, jamais un autre hub ni une session
#   fermée, aucun grant academio, outil éteint = 404 ;
# - la matière : champs, listes de choix avec libellés v1, personnes proposées ;
# - les écritures passent par les portes existantes, et « Supprimer la session »
#   (admins, sans inscrit·e) a désormais sa porte d'API, jumelle de l'écran.
class ApiMyAcademyReglagesTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:two)
    @autre = users(:one)
    memberships(:one_wallonie).update_column(:role, "member")
    memberships(:two_wallonie).update_column(:role, "member")
    @type = @hub.training_types.create!(name: "Concepteur·rice de forêts comestibles", color: "#EF4444")
    @lieu = @hub.training_locations.create!(name: "Les 4 Sources")
    hubs(:catalunya).training_locations.create!(name: "Lleida")
    @fanny = Contact.create!(hub: @hub, kind: "person", first_name: "Fanny", last_name: "Exemple", email: "fanny@exemple.org")
    @fanny.ranger_dans_academy!
    @activity = Project.create!(hub: @hub, name: "CFC 2027", kind: "academy", academy_status: "planned",
                                registration_mode: "closed", creator: @moi, access: "invite_only", training_type: @type,
                                starts_on: Date.new(2027, 1, 9), ends_on: Date.new(2027, 1, 10))
    @activity.project_memberships.create!(user: @moi)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @moi).root_recording
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def lire(id = @list.id)
    get "/api/v1/my/academy/sessions/#{id}/settings"
    assert_response :success
    JSON.parse(response.body)["academy_session_reglages"]
  end

  def inscrire!
    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Jeanne", last_name: "Exemple", email: "jeanne@exemple.org")
    Recording.compose!(bucket: @activity, creator: @moi, parent: @list,
                       recordable: Participant.new(contact_id: contact.id, status: "registered", source: "manual"), title: "Jeanne")
  end

  test "la matière de l'écran v1, et l'onglet Réglages de l'en-tête mène à la v2" do
    r = lire
    assert_equal @activity.id, r["projet_id"]
    c = r["champs"]
    assert_equal [ "CFC 2027", "2027-01-09", "2027-01-10" ], c.values_at("nom", "du", "au")
    assert_equal [ @type.id, nil, "planned", "closed" ], c.values_at("training_type_id", "training_location_id", "academy_status", "registration_mode")
    assert_equal [ "Les 4 Sources" ], r["lieux"].map { |l| l["nom"] }, "les lieux du hub, et seulement eux"
    assert_includes r["statuts"], { "cle" => "published", "libelle" => "Publiée" }
    assert_equal %w[Ouverte Sur\ invitation Fermée], r["modes"].map { |m| m["libelle"] }
    assert_equal [ "Fanny EXEMPLE" ], r["animateurs_proposables"].map { |p| p["nom"] }
    assert_includes r["acces_proposables"].map { |p| p["id"] }, @fanny.id
    assert r["gabarit"]
    assert_equal "/app/academy/sessions/#{@list.id}/pricing", r.dig("prix", "modifier")
    assert_equal({ "admin" => false, "inscrits" => 0, "possible" => false, "jours" => 30 }, r["suppression"])
    assert_equal "/app/academy/sessions/#{@list.id}/settings", r.dig("entete", "reglages")

    get "/api/v1/my/academy/sessions/#{@list.id}"
    assert_equal "/app/academy/sessions/#{@list.id}/settings", JSON.parse(response.body).dig("academy_session", "reglages")
  end

  test "les écritures passent par les portes existantes et se relisent" do
    patch "/api/v1/projects/#{@activity.id}/training", headers: ORIGINE, as: :json,
          params: { academy_status: "published", registration_mode: "open", training_location_id: @lieu.id,
                    max_participants: 12, documents_sent: true, facilitator_ids: [ @fanny.id ], checklist: "Salle\nRepas" }
    assert_response :success
    patch "/api/v1/projects/#{@activity.id}", headers: ORIGINE, as: :json, params: { name: "CFC printemps 2027", ends_on: "" }
    assert_response :success

    c = lire["champs"]
    assert_equal [ "CFC printemps 2027", nil, "published", "open", @lieu.id, 12, true, [ @fanny.id ], "Salle\nRepas" ],
                 c.values_at("nom", "au", "academy_status", "registration_mode", "training_location_id", "max_participants", "documents_sent", "facilitator_ids", "checklist")
  end

  test "« Supprimer la session » : admins seulement, jamais avec des inscrit·es" do
    patch "/api/v1/projects/#{@activity.id}/training/trash", headers: ORIGINE
    assert_response :forbidden
    assert_equal "admins_only", JSON.parse(response.body).dig("error", "code")

    memberships(:two_wallonie).update!(role: "admin")
    registered = inscrire!
    assert_equal({ "admin" => true, "inscrits" => 1, "possible" => false, "jours" => 30 }, lire["suppression"])
    patch "/api/v1/projects/#{@activity.id}/training/trash", headers: ORIGINE
    assert_response :unprocessable_content
    assert_equal({ "code" => "has_participants", "count" => 1 }, JSON.parse(response.body)["error"])
    assert_not @activity.reload.trashed?

    registered.update!(status: "trashed", trashed_at: Time.current)
    assert lire["suppression"]["possible"]
    patch "/api/v1/projects/#{@activity.id}/training/trash", headers: ORIGINE
    assert_response :success
    assert_equal "trashed", @activity.reload.status
    get "/api/v1/my/academy/sessions/#{@list.id}/settings"
    assert_response :not_found
  end

  test "une session fermée, un autre hub, une liste qui n'est pas Academy, un outil éteint : 404" do
    Current.set(session: nil, user: @autre) do
      closed = Project.create!(hub: @hub, name: "Fermée", kind: "academy", academy_status: "planned", registration_mode: "closed",
                               creator: @autre, access: "invite_only")
      closed.project_memberships.create!(user: @autre)
      @fermee = closed.install_tool!(kind: "participant_list", name: "P", creator: @autre).root_recording
      elsewhere = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "academy", academy_status: "planned",
                                 registration_mode: "closed", creator: @autre, access: "invite_only")
      elsewhere.project_memberships.create!(user: @autre)
      @ailleurs = elsewhere.install_tool!(kind: "participant_list", name: "P", creator: @autre).root_recording
      circle = Project.create!(hub: @hub, name: "Cercle", kind: "circle", creator: @autre)
      circle.project_memberships.create!(user: @autre)
      circle.project_memberships.create!(user: @moi)
      @cercle = circle.install_tool!(kind: "participant_list", name: "P", creator: @autre).root_recording
    end
    [ @fermee, @ailleurs, @cercle ].each do |l|
      get "/api/v1/my/academy/sessions/#{l.id}/settings"
      assert_response :not_found
    end
    patch "/api/v1/projects/#{@fermee.bucket_id}/training/trash", headers: ORIGINE
    assert_response :not_found

    assert_not InterfaceGrant.exists?(user: @moi, hub: @hub, interface: "academio")
    lire
    @hub.update!(disabled_tools: [ "participant_list" ])
    get "/api/v1/my/academy/sessions/#{@list.id}/settings"
    assert_response :not_found
  end
end
