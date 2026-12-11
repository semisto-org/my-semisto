require "test_helper"

# v2, les gestes des carnets de l'Espace Membre, jumeaux des écrans My Semisto
# `MySemisto::CarnetProposalsController`, `CarnetRequestsController` et
# `CarnetWorkshopController` (dont `CarnetsPhase2Test` garde les vues). Ce que
# ce banc gèle :
# - proposer un sujet dans un de mes hubs (relecteurs prévenus), envoyer mon
#   document par envoi direct, retirer ma proposition ; jamais celle d'un autre ;
# - les sujets demandés : poser, voter, retirer son vote, retirer sa demande
#   tant que personne d'autre n'a voté ; jamais ceux d'un autre hub ;
# - l'atelier : réservé à l'équipe éditoriale, chaque geste à son rôle, une
#   étape dépassée répond 409 ; le graphiste publie avec son PDF ;
# - en prise d'identité : la lecture oui, aucun geste.
# Personnes fictives.
class ApiMyNotebookGesturesTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @one = users(:one)
    @two = users(:two)
  end

  def body = JSON.parse(response.body)
  def code = body.dig("error", "code")

  def jeton(user)
    { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: @hub, name: "carnets-#{SecureRandom.hex(3)}", scopes: %w[projecto]).raw_token}",
      "X-Hub-Id" => @hub.id.to_s }
  end

  def envoi!(user, fichier, type)
    ActiveStorage::Blob.create_and_upload!(io: file_fixture(fichier).open, filename: fichier, content_type: type,
                                           metadata: { "api_upload" => { "user_id" => user.id, "hub_id" => @hub.id } }).signed_id
  end

  def proposition!(member: @two.member, title: "Les haies fruitières")
    Carnet.propose(member: member, hub: @hub, attributes: { title: title, description: "<div>Planter une haie.</div>" })
  end

  # ── Proposer ──────────────────────────────────────────────────────────────

  test "proposer un sujet : à mon nom, dans mon seul hub, relecteurs prévenus ; un sujet vide revient avec le champ" do
    h = jeton(@two)
    get "/api/v1/my/notebooks", headers: h
    assert_equal [ { "id" => @hub.id, "nom" => @hub.name } ], body.dig("notebooks", "hubs")

    post "/api/v1/my/notebooks/proposals", headers: h, as: :json, params: { title: "  " }
    assert_response :unprocessable_content
    assert_equal "invalid", code
    assert body.dig("error", "fields", "title").present?

    assert_enqueued_emails(CarnetTeamMember.recipients(@hub, :reviewer).size) do
      post "/api/v1/my/notebooks/proposals", headers: h, as: :json,
           params: { title: "Les champignons du jardin-forêt", description: "<div>Les reconnaître.</div>" }
    end
    assert_response :created
    carnet = Carnet.find(body["proposal_id"])
    assert_equal [ @hub, @two.member, "topic_proposed" ], [ carnet.hub, carnet.proposed_by, carnet.stage ]
    assert_equal I18n.t("carnets.proposals.flash.sent"), body["message"]
    p = body.dig("notebooks", "propositions").sole
    assert_equal [ carnet.id, true, nil ], [ p["id"], p["retirer"], p["envoi"] ]
  end

  test "avec deux hubs, le hub se choisit ; un hub où je n'adhère pas est refusé" do
    h = jeton(@one)
    catalunya = hubs(:catalunya)
    post "/api/v1/my/notebooks/proposals", headers: h, as: :json, params: { title: "Sans hub" }
    assert_response :unprocessable_content
    autre = Hub.create!(name: "Hub fictif", slug: "hub-fictif-#{SecureRandom.hex(2)}")
    post "/api/v1/my/notebooks/proposals", headers: h, as: :json, params: { title: "Ailleurs", hub_id: autre.id }
    assert_response :unprocessable_content
    post "/api/v1/my/notebooks/proposals", headers: h, as: :json, params: { title: "À Barcelone", hub_id: catalunya.id }
    assert_response :created
    assert_equal catalunya, Carnet.find(body["proposal_id"]).hub
  end

  test "envoyer mon document une fois le sujet validé ; une nouvelle version le remplace ; jamais avant, jamais celui d'un autre" do
    carnet = proposition!
    h = jeton(@two)
    doc = envoi!(@two, "notes-brutes.docx", "application/vnd.openxmlformats-officedocument.wordprocessingml.document")

    patch "/api/v1/my/notebooks/proposals/#{carnet.id}/manuscript", headers: h, as: :json, params: { manuscript: doc }
    assert_response :conflict
    assert_equal "wrong_stage", code

    carnet.approve_topic!
    get "/api/v1/my/notebooks", headers: h
    assert_equal "Envoyer mon document", body.dig("notebooks", "propositions", 0, "envoi", "bouton")

    patch "/api/v1/my/notebooks/proposals/#{carnet.id}/manuscript", headers: h, as: :json, params: {}
    assert_response :unprocessable_content
    assert_equal "manuscript_missing", code

    ailleurs = ActiveStorage::Blob.create_and_upload!(io: file_fixture("document.pdf").open, filename: "x.pdf", content_type: "application/pdf").signed_id
    patch "/api/v1/my/notebooks/proposals/#{carnet.id}/manuscript", headers: h, as: :json, params: { manuscript: ailleurs }
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", code

    patch "/api/v1/my/notebooks/proposals/#{carnet.id}/manuscript", headers: jeton(@one), as: :json, params: { manuscript: envoi!(@one, "document.pdf", "application/pdf") }
    assert_response :not_found

    patch "/api/v1/my/notebooks/proposals/#{carnet.id}/manuscript", headers: h, as: :json, params: { manuscript: doc }
    assert_response :success
    assert_equal I18n.t("carnets.proposals.flash.manuscript_sent"), body["message"]
    assert_equal [ "manuscript_submitted", 1 ], [ carnet.reload.stage, carnet.manuscript_version ]
    assert_equal "Envoyer une nouvelle version", body.dig("notebooks", "propositions", 0, "envoi", "bouton")

    patch "/api/v1/my/notebooks/proposals/#{carnet.id}/manuscript", headers: h, as: :json, params: { manuscript: envoi!(@two, "document.pdf", "application/pdf") }
    assert_response :success
    assert_equal 2, carnet.reload.manuscript_version
  end

  test "un document d'un type inconnu est refusé" do
    carnet = proposition!
    carnet.approve_topic!
    image = envoi!(@two, "avatar.png", "image/png")
    patch "/api/v1/my/notebooks/proposals/#{carnet.id}/manuscript", headers: jeton(@two), as: :json, params: { manuscript: image }
    assert_response :unprocessable_content
    assert_equal "invalid", code
    assert_equal "topic_approved", carnet.reload.stage
  end

  test "retirer ma proposition tant qu'elle n'est pas en mise en forme ; pas celle d'un autre" do
    carnet = proposition!
    delete "/api/v1/my/notebooks/proposals/#{carnet.id}", headers: jeton(@one)
    assert_response :not_found
    h = jeton(@two)
    delete "/api/v1/my/notebooks/proposals/#{carnet.id}", headers: h
    assert_response :success
    assert_equal I18n.t("carnets.proposals.flash.withdrawn"), body["message"]
    assert_not Carnet.exists?(carnet.id)

    en_forme = proposition!(title: "En mise en forme")
    en_forme.update_columns(stage: "in_design")
    delete "/api/v1/my/notebooks/proposals/#{en_forme.id}", headers: h
    assert_response :conflict
    assert Carnet.exists?(en_forme.id)
  end

  # ── Les sujets demandés ───────────────────────────────────────────────────

  test "demander un sujet (je vote d'office), un autre vote, les plus votées montent ; retirer son vote" do
    h2 = jeton(@two)
    post "/api/v1/my/notebooks/requests", headers: h2, as: :json, params: { title: "" }
    assert_response :unprocessable_content
    assert body.dig("error", "fields", "title").present?

    post "/api/v1/my/notebooks/requests", headers: h2, as: :json, params: { title: "Tailler un jeune fruitier", description: "<div>Les trois premières années.</div>" }
    assert_response :created
    taille = CarnetRequest.find(body["request_id"])
    assert_equal I18n.t("carnets.requests.flash.created"), body["message"]
    post "/api/v1/my/notebooks/requests", headers: h2, as: :json, params: { title: "Les mares" }
    mares = CarnetRequest.find(body["request_id"])

    h1 = jeton(@one)
    post "/api/v1/my/notebooks/requests/#{mares.id}/vote", headers: h1
    assert_response :success
    ouvertes = body.dig("requests", "ouvertes")
    assert_equal [ "Les mares", "Tailler un jeune fruitier" ], ouvertes.map { _1["titre"] }
    assert_equal [ 2, true, false ], ouvertes.first.values_at("votes", "vote", "retirer")
    assert_equal [ 1, false ], ouvertes.second.values_at("votes", "vote")
    assert_match(/\ADemandé par Two le /, ouvertes.second["demandee"])
    assert_includes ouvertes.second["description_html"], "Les trois premières années."

    get "/api/v1/my/notebooks/requests", headers: h2
    assert_equal [ false, true ], body.dig("requests", "ouvertes").map { _1["retirer"] }, "ma demande votée par un autre ne se retire plus"

    delete "/api/v1/my/notebooks/requests/#{mares.id}/vote", headers: h1
    assert_response :success
    assert_equal [ 1, 1 ], body.dig("requests", "ouvertes").map { _1["votes"] }
    assert_equal 0, taille.votes.where(member: @one.member).count
  end

  test "retirer sa demande tant que personne d'autre n'a voté ; une demande d'un autre hub est introuvable" do
    demande = CarnetRequest.create!(hub: @hub, member: @two.member, title: "Les haies")
    demande.vote!(@one.member)
    delete "/api/v1/my/notebooks/requests/#{demande.id}", headers: jeton(@two)
    assert_response :conflict
    assert_equal "cannot_withdraw", code
    demande.unvote!(@one.member)
    delete "/api/v1/my/notebooks/requests/#{demande.id}", headers: jeton(@one)
    assert_response :conflict, "pas la mienne"
    delete "/api/v1/my/notebooks/requests/#{demande.id}", headers: jeton(@two)
    assert_response :success
    assert_not CarnetRequest.exists?(demande.id)

    ailleurs = CarnetRequest.create!(hub: Hub.create!(name: "Hub fictif", slug: "hub-fictif-#{SecureRandom.hex(2)}"), title: "Ailleurs")
    post "/api/v1/my/notebooks/requests/#{ailleurs.id}/vote", headers: jeton(@two)
    assert_response :not_found
    get "/api/v1/my/notebooks/requests", headers: jeton(@two)
    assert_not_includes body.dig("requests", "ouvertes").map { _1["id"] }, ailleurs.id
  end

  test "les demandes réalisées montrent le carnet en ligne qui y répond" do
    carnet = @hub.carnets.new(created_by: @one)
    carnet.apply({ title: "La greffe" }, pdf: fixture_file_upload("document.pdf", "application/pdf"), author_ids: [], publish: true)
    CarnetRequest.create!(hub: @hub, title: "Greffer").fulfill!(carnet)
    get "/api/v1/my/notebooks/requests", headers: jeton(@two)
    assert_equal [ { "id" => CarnetRequest.last.id, "titre" => "Greffer", "carnet" => { "id" => carnet.id, "titre" => "La greffe" } } ],
                 body.dig("requests", "realisees")
  end

  # ── L'atelier ─────────────────────────────────────────────────────────────

  test "l'atelier est réservé à l'équipe éditoriale ; ses cartes ne montrent que les gestes de mon rôle" do
    carnet = proposition!
    get "/api/v1/my/notebooks/workshop", headers: jeton(@two)
    assert_response :forbidden
    assert_equal "not_in_team", code

    CarnetTeamMember.assign!(@hub, :designer, [ @two.member.id ])
    get "/api/v1/my/notebooks/workshop", headers: jeton(@two)
    assert_response :success
    carte = body.dig("workshop", "groupes", "review").sole
    assert_equal [ carnet.id, "Sujet à valider", [] ], carte.values_at("id", "etat", "gestes")
    patch "/api/v1/my/notebooks/workshop/#{carnet.id}/approve_topic", headers: jeton(@two), as: :json
    assert_response :forbidden
    assert_equal "not_your_role", code

    get "/api/v1/my/notebooks/workshop", headers: jeton(@one)
    carte = body.dig("workshop", "groupes", "review").sole
    assert_equal %w[approve_topic decline], carte["gestes"]
    assert_equal "two@example.com", carte.dig("auteur", "email")
    assert_match(/\AProposé par Two le /, carte["propose"])
  end

  test "le circuit par l'atelier : sujet validé, document validé, publié avec le PDF ; une étape dépassée répond 409" do
    carnet = proposition!
    h = jeton(@one)
    patch "/api/v1/my/notebooks/workshop/#{carnet.id}/approve_topic", headers: h, as: :json, params: { note: "Belle idée." }
    assert_response :success
    assert_equal I18n.t("carnets.workshop.flash.approve_topic"), body["message"]
    assert_equal [ "topic_approved", "Belle idée." ], [ carnet.reload.stage, carnet.review_note ]
    carte = body.dig("workshop", "groupes", "author").sole
    assert_equal I18n.t("carnets.workshop.waiting_author.topic_approved"), carte["attente"]

    patch "/api/v1/my/notebooks/workshop/#{carnet.id}/approve_topic", headers: h, as: :json
    assert_response :conflict
    assert_equal "wrong_stage", code

    carnet.submit_manuscript!(fixture_file_upload("document.pdf", "application/pdf"))
    get "/api/v1/my/notebooks/workshop", headers: h
    carte = body.dig("workshop", "groupes", "review").sole
    assert_equal %w[approve_manuscript request_changes decline], carte["gestes"]
    assert_equal [ "document.pdf", "version 1" ], carte["manuscrit"].values_at("filename", "version")
    assert carte.dig("manuscrit", "download_url").present?

    patch "/api/v1/my/notebooks/workshop/#{carnet.id}/approve_manuscript", headers: h, as: :json
    assert_equal "in_design", carnet.reload.stage
    patch "/api/v1/my/notebooks/workshop/#{carnet.id}/publish", headers: h, as: :json
    assert_response :unprocessable_content
    assert_equal "pdf_required", code
    # Les octets font foi : une image annoncée « PDF » est refusée, le carnet reste en mise en forme.
    faux = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "carnet.pdf", content_type: "application/pdf",
                                                  metadata: { "api_upload" => { "user_id" => @one.id, "hub_id" => @hub.id } }).signed_id
    patch "/api/v1/my/notebooks/workshop/#{carnet.id}/publish", headers: h, as: :json, params: { pdf: faux }
    assert_response :unprocessable_content
    assert_equal "pdf_invalid", code
    assert_equal "in_design", carnet.reload.stage
    patch "/api/v1/my/notebooks/workshop/#{carnet.id}/publish", headers: h, as: :json, params: { pdf: envoi!(@one, "document.pdf", "application/pdf") }
    assert_response :success
    assert_equal I18n.t("carnets.workshop.flash.published"), body["message"]
    assert carnet.reload.published?
    assert_equal [ { "id" => carnet.id, "titre" => carnet.title, "etape" => "published", "etat" => "En ligne", "en_ligne" => true } ],
                 body.dig("workshop", "issues")

    patch "/api/v1/my/notebooks/workshop/#{carnet.id}/vanish", headers: h, as: :json
    assert_response :unprocessable_content
    assert_equal "unknown_step", code
  end

  test "décliner avec un mot ; une proposition d'un autre hub est introuvable" do
    carnet = proposition!
    patch "/api/v1/my/notebooks/workshop/#{carnet.id}/decline", headers: jeton(@one), as: :json, params: { note: "Déjà traité." }
    assert_response :success
    assert_equal [ "declined", "Déjà traité." ], [ carnet.reload.stage, carnet.decline_note ]

    autre = Hub.create!(name: "Hub fictif", slug: "hub-fictif-#{SecureRandom.hex(2)}")
    ailleurs = Carnet.create!(hub: autre, title: "Ailleurs", proposed_by: @two.member, stage: "topic_proposed", stage_changed_at: Time.current)
    patch "/api/v1/my/notebooks/workshop/#{ailleurs.id}/approve_topic", headers: jeton(@one), as: :json
    assert_response :not_found
  end

  # ── Le HTML des descriptifs ───────────────────────────────────────────────

  test "les descriptifs sortent assainis : ni script, ni gestionnaire d'événement, ni lien javascript:" do
    piege = %(<div>Planter<script>alert(1)</script><img src="x" onerror="alert(2)"><a href="javascript:alert(3)">ici</a></div>)
    carnet = @hub.carnets.new(created_by: @one)
    carnet.apply({ title: "La greffe", description: piege }, pdf: fixture_file_upload("document.pdf", "application/pdf"), author_ids: [], publish: true)
    proposition!(title: "Les haies").update!(description: piege)
    CarnetRequest.create!(hub: @hub, member: @two.member, title: "Les mares", description: piege)

    sorties = []
    get "/api/v1/my/notebooks", headers: jeton(@two)
    sorties << body.dig("notebooks", "carnets").sole["description_html"]
    get "/api/v1/my/notebooks/requests", headers: jeton(@two)
    sorties << body.dig("requests", "ouvertes").sole["description_html"]
    get "/api/v1/my/notebooks/workshop", headers: jeton(@one)
    sorties << body.dig("workshop", "groupes", "review").sole["description_html"]

    sorties.each do |html|
      assert_includes html, "Planter"
      assert_no_match(/<script|onerror|javascript:/i, html)
    end
  end

  # ── Prise d'identité ──────────────────────────────────────────────────────

  test "en prise d'identité : lire oui, proposer, voter et les gestes de l'atelier non" do
    carnet = proposition!
    demande = CarnetRequest.create!(hub: @hub, member: @two.member, title: "Les haies")
    sign_in_as @one
    @one.update!(superadmin: true)
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @two.id, hub_id: @hub.id }

    get "/api/v1/my/notebooks/requests"
    assert_response :success
    assert_no_difference -> { Carnet.count } do
      post "/api/v1/my/notebooks/proposals", headers: ORIGINE, as: :json, params: { title: "En son nom" }
    end
    assert_response :forbidden
    assert_equal "impersonation_refused", code
    delete "/api/v1/my/notebooks/proposals/#{carnet.id}", headers: ORIGINE
    assert_response :forbidden
    post "/api/v1/my/notebooks/requests/#{demande.id}/vote", headers: ORIGINE
    assert_response :forbidden
    post "/api/v1/my/notebooks/requests", headers: ORIGINE, as: :json, params: { title: "En son nom" }
    assert_response :forbidden
  end

  test "réservé aux membres de l'association ; un jeton sans projecto 403" do
    @two.member.member_enrollments.destroy_all
    %w[/api/v1/my/notebooks/requests /api/v1/my/notebooks/workshop].each do |path|
      get path, headers: jeton(@two)
      assert_response :forbidden
      assert_equal "not_a_member", code
    end
    planto = { "Authorization" => "Bearer #{ApiToken.create!(user: @one, hub: @hub, name: "p-#{SecureRandom.hex(3)}", scopes: %w[planto]).raw_token}" }
    get "/api/v1/my/notebooks/requests", headers: planto
    assert_response :forbidden
    assert_equal "insufficient_scope", code
  end
end
