require "test_helper"

# v2 : les volets de réglage de Semisto Experience dans l'Academy en React.
# Ce que lisent les formateur·rices (`GET /my/academy/experience/formateurs`),
# la convention (`…/convention`) et la répartition (`…/repartition`), comme les
# écrans v1 ; même garde (le grant `academio` dans le hub courant), et rien
# d'un autre hub. Les gestes passent par les routes de la lentille déjà là.
class ApiMyAcademyExperienceReglagesTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    travel_to Time.zone.local(2026, 10, 7, 10)
    @hub = hubs(:wallonie)
    @ailleurs = hubs(:catalunya)
    @moi = users(:one)
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "academio") { |g| g.granted_by = @moi }
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  teardown { travel_back }

  def personne(hub, prenom, email: "#{prenom.downcase}@exemple.org")
    hub.contacts.create!(kind: "person", first_name: prenom, last_name: "Exemple", email: email)
  end

  test "les formateur·rices : tri par nom, adhésion, propositions vivantes, lien, candidat·es de l'annuaire Academy" do
    zoe = ExperienceTrainer.for_contact!(hub: @hub, contact: personne(@hub, "Zoé"))
    zoe.update!(invitation_sent_at: Time.zone.local(2026, 10, 1, 9))
    alix = ExperienceTrainer.for_contact!(hub: @hub, contact: personne(@hub, "Alix", email: nil))
    type = @hub.training_types.create!(name: "Semisto Experience", experience: true)
    convention = @hub.experience_agreements.create!(body: "<p>Article 1</p>")
    [ "submitted", "declined" ].each_with_index do |statut, i|
      slot = @hub.experience_slots.create!(training_type: type, date: Date.new(2027, 3 + i, 13), start_time: "09:30", end_time: "15:30")
      @hub.experience_proposals.create!(experience_slot: slot, experience_trainer: zoe, experience_agreement: convention, status: statut,
                                        agreement_accepted_at: Time.current, title: "Greffer", summary: "Une journée.", max_participants: 12,
                                        billing_name: "Zoé Exemple", billing_number: "BE0000000000")
    end
    candidate = personne(@hub, "Basile")
    candidate.ranger_dans_academy!
    personne(@hub, "Hors annuaire")
    ExperienceTrainer.for_contact!(hub: @ailleurs, contact: personne(@ailleurs, "Núria"))

    get "/api/v1/my/academy/experience/formateurs"
    assert_response :success
    f = JSON.parse(response.body)["academy_experience_formateurs"]
    assert_equal [ alix.id, zoe.id ], f["formateurs"].map { |t| t["id"] }, "tri par nom, rien d'un autre hub"
    z = f["formateurs"].last
    assert_equal({ "cle" => "none", "libelle" => "Pas encore membre" }, z["adhesion"])
    assert_equal 1, z["propositions"], "une proposition déclinée ne compte pas"
    assert_equal "1 proposition", z["propositions_libelle"]
    assert_equal "2026-10-01", z["invitation_envoyee_le"]
    assert_equal "zoé@exemple.org", z["email"]
    assert_match %r{/experience/#{zoe.reload.token}\z}, z["lien"]
    a = f["formateurs"].first
    assert_nil a["email"]
    assert_nil a["propositions_libelle"]
    assert_equal [ candidate.id ], f["candidats"].map { |c| c["id"] }, "l'annuaire Academy, sans les personnes déjà invitées"
    assert_equal "/app/academy/experience/formateurs", f["volets"].find { |v| v["cle"] == "trainers" }["url"]
  end

  test "la convention : la version en vigueur, son texte, les versions et qui les a publiées" do
    get "/api/v1/my/academy/experience/convention"
    assert_response :success
    c = JSON.parse(response.body)["academy_experience_convention"]
    assert_nil c["en_vigueur"]
    assert_equal [], c["versions"]

    @hub.experience_agreements.create!(body: "<p>Article 1</p>", published_by: @moi)
    travel 2.days
    @hub.experience_agreements.create!(body: "<p>Article 2</p>")
    @ailleurs.experience_agreements.create!(body: "<p>Article ailleurs</p>")
    get "/api/v1/my/academy/experience/convention"
    c = JSON.parse(response.body)["academy_experience_convention"]
    assert_equal 2, c.dig("en_vigueur", "version")
    assert_equal "2026-10-09", c.dig("en_vigueur", "depuis")
    assert_includes c.dig("en_vigueur", "corps_html"), "Article 2"
    assert_equal [ [ 2, "2026-10-09", nil ], [ 1, "2026-10-07", @moi.display_name ] ], c["versions"].map { |v| [ v["version"], v["date"], v["par"] ] }
  end

  # Durcissement : le texte servi par l'API passe au crible d'ActionText, comme
  # les notes d'un type : un client autre que l'écran ne reçoit ni script ni
  # gestionnaire d'événement.
  test "l'API de la lentille sert aussi la convention assainie" do
    @hub.experience_agreements.create!(body: %(<p onclick="alert(1)">Article 1</p><script>alert(2)</script>), published_by: @moi)
    get "/api/v1/academio/experience_agreements"
    assert_response :success
    corps = JSON.parse(response.body)["experience_agreements"].first["body"]
    assert_includes corps, "Article 1"
    assert_no_match(/<script|onclick/, corps)
  end

  test "la convention sert un HTML assaini" do
    @hub.experience_agreements.create!(body: %(<p onclick="alert(1)">Article 1</p><script>alert(2)</script><img src="x" onerror="alert(3)">), published_by: @moi)
    get "/api/v1/my/academy/experience/convention"
    html = JSON.parse(response.body).dig("academy_experience_convention", "en_vigueur", "corps_html")
    assert_includes html, "Article 1"
    assert_no_match(/<script|onclick|onerror/, html)
  end

  test "la répartition : en vigueur, le modèle du formulaire, les projets du hub, l'historique" do
    get "/api/v1/my/academy/experience/repartition"
    r = JSON.parse(response.body)["academy_experience_repartition"]
    assert_nil r["en_vigueur"]
    assert_equal({ "depuis" => "2026-10-07", "formateur" => 70, "pole" => 20, "projet" => 10, "pot_id" => nil }, r["modele"])

    Current.set(session: nil, user: @moi) do
      @jardin = @hub.projects.create!(name: "Jardin pédagogique", kind: "circle", creator: @moi, status: "active")
      @hub.projects.create!(name: "Une session", kind: "academy", creator: @moi, status: "active")
      @hub.projects.create!(name: "Projet clos", kind: "circle", creator: @moi, status: "archived")
    end
    @hub.experience_share_rules.create!(effective_from: Date.new(2026, 1, 1), trainer_percent: 70, pole_percent: 20, project_percent: 10, pot_project: @jardin)
    @hub.experience_share_rules.create!(effective_from: Date.new(2027, 1, 1), trainer_percent: 50, pole_percent: 30, project_percent: 20)
    @ailleurs.experience_share_rules.create!(effective_from: Date.new(2026, 6, 1), trainer_percent: 60, pole_percent: 20, project_percent: 20)

    get "/api/v1/my/academy/experience/repartition"
    r = JSON.parse(response.body)["academy_experience_repartition"]
    assert_equal({ "libelle" => "70 / 20 / 10", "depuis" => "2026-01-01", "pot" => "Jardin pédagogique" }, r["en_vigueur"], "la règle à venir n'est pas en vigueur")
    assert_equal @jardin.id, r.dig("modele", "pot_id")
    assert_includes r["projets"], { "id" => @jardin.id, "nom" => "Jardin pédagogique" }
    noms = r["projets"].map { |p| p["nom"] }
    assert_not_includes noms, "Une session"
    assert_not_includes noms, "Projet clos"
    assert_equal Project.where(hub: @hub, status: "active").where.not(kind: "academy").count, r["projets"].size, "rien d'un autre hub"
    assert_equal "sans projet", r["sans_pot"]
    assert_equal [ [ "50 / 30 / 20", "2027-01-01", nil ], [ "70 / 20 / 10", "2026-01-01", "Jardin pédagogique" ] ],
                 r["historique"].map { |h| [ h["libelle"], h["depuis"], h["pot"] ] }
  end

  test "les gestes de l'écran passent par les routes de la lentille, avec la session de l'écran" do
    post "/api/v1/academio/experience_agreements", params: { body: "<p>Version écran</p>" }, headers: ORIGINE, as: :json
    assert_response :created
    post "/api/v1/academio/experience_share_rules",
         params: { effective_from: "2026-11-01", trainer_percent: 60, pole_percent: 30, project_percent: 20 }, headers: ORIGINE, as: :json
    assert_response :unprocessable_content
    assert JSON.parse(response.body).dig("error", "messages").any?, "le total qui ne fait pas 100 a son message"
    post "/api/v1/academio/experience_trainers", params: { first_name: "Inès", last_name: "Exemple", email: "ines@exemple.org" }, headers: ORIGINE, as: :json
    assert_response :created
    get "/api/v1/my/academy/experience/formateurs"
    assert_equal [ "Inès EXEMPLE" ], JSON.parse(response.body).dig("academy_experience_formateurs", "formateurs").map { |t| t["nom"] }
  end

  test "sans le grant academio : 403 sur les trois lectures" do
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    %w[formateurs convention repartition].each do |volet|
      get "/api/v1/my/academy/experience/#{volet}"
      assert_response :forbidden, volet
    end
  end

  test "le grant d'un autre hub ne suffit pas" do
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @ailleurs, interface: "academio") { |g| g.granted_by = @moi }
    get "/api/v1/my/academy/experience/convention"
    assert_response :forbidden
  end
end
