require "test_helper"

# v2, les gestes des carnets de l'Espace Membre, jumeaux des écrans My Semisto
# `MySemisto::NotebookProposalsController`, `NotebookRequestsController` et
# `NotebookWorkshopController` (dont `NotebooksPhase2Test` garde les vues). Ce que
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

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @one = users(:one)
    @two = users(:two)
  end

  def body = JSON.parse(response.body)
  def code = body.dig("error", "code")

  def token(user)
    { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: @hub, name: "notebooks-#{SecureRandom.hex(3)}", scopes: %w[projecto]).raw_token}",
      "X-Hub-Id" => @hub.id.to_s }
  end

  def sending!(user, file, type)
    ActiveStorage::Blob.create_and_upload!(io: file_fixture(file).open, filename: file, content_type: type,
                                           metadata: { "api_upload" => { "user_id" => user.id, "hub_id" => @hub.id } }).signed_id
  end

  def proposal!(member: @two.member, title: "Les haies fruitières")
    Notebook.propose(member: member, hub: @hub, attributes: { title: title, description: "<div>Planter une haie.</div>" })
  end

  # ── Proposer ──────────────────────────────────────────────────────────────

  test "proposer un sujet : à mon nom, dans mon seul hub, relecteurs prévenus ; un sujet vide revient avec le champ" do
    h = token(@two)
    get "/api/v1/my/notebooks", headers: h
    assert_equal [ { "id" => @hub.id, "name" => @hub.name } ], body.dig("notebooks", "hubs")

    post "/api/v1/my/notebooks/proposals", headers: h, as: :json, params: { title: "  " }
    assert_response :unprocessable_content
    assert_equal "invalid", code
    assert body.dig("error", "fields", "title").present?

    assert_enqueued_emails(NotebookTeamMember.recipients(@hub, :reviewer).size) do
      post "/api/v1/my/notebooks/proposals", headers: h, as: :json,
           params: { title: "Les champignons du jardin-forêt", description: "<div>Les reconnaître.</div>" }
    end
    assert_response :created
    notebook = Notebook.find(body["proposal_id"])
    assert_equal [ @hub, @two.member, "topic_proposed" ], [ notebook.hub, notebook.proposed_by, notebook.stage ]
    assert_equal I18n.t("carnets.proposals.flash.sent"), body["message"]
    p = body.dig("notebooks", "proposals").sole
    assert_equal [ notebook.id, true, nil ], [ p["id"], p["remove"], p["sending"] ]
  end

  test "avec deux hubs, le hub se choisit ; un hub où je n'adhère pas est refusé" do
    h = token(@one)
    catalunya = hubs(:catalunya)
    post "/api/v1/my/notebooks/proposals", headers: h, as: :json, params: { title: "Sans hub" }
    assert_response :unprocessable_content
    other = Hub.create!(name: "Hub fictif", slug: "hub-fictif-#{SecureRandom.hex(2)}")
    post "/api/v1/my/notebooks/proposals", headers: h, as: :json, params: { title: "Ailleurs", hub_id: other.id }
    assert_response :unprocessable_content
    post "/api/v1/my/notebooks/proposals", headers: h, as: :json, params: { title: "À Barcelone", hub_id: catalunya.id }
    assert_response :created
    assert_equal catalunya, Notebook.find(body["proposal_id"]).hub
  end

  test "envoyer mon document une fois le sujet validé ; une nouvelle version le remplace ; jamais avant, jamais celui d'un autre" do
    notebook = proposal!
    h = token(@two)
    doc = sending!(@two, "notes-brutes.docx", "application/vnd.openxmlformats-officedocument.wordprocessingml.document")

    patch "/api/v1/my/notebooks/proposals/#{notebook.id}/manuscript", headers: h, as: :json, params: { manuscript: doc }
    assert_response :conflict
    assert_equal "wrong_stage", code

    notebook.approve_topic!
    get "/api/v1/my/notebooks", headers: h
    assert_equal "Envoyer mon document", body.dig("notebooks", "proposals", 0, "sending", "button")

    patch "/api/v1/my/notebooks/proposals/#{notebook.id}/manuscript", headers: h, as: :json, params: {}
    assert_response :unprocessable_content
    assert_equal "manuscript_missing", code

    elsewhere = ActiveStorage::Blob.create_and_upload!(io: file_fixture("document.pdf").open, filename: "x.pdf", content_type: "application/pdf").signed_id
    patch "/api/v1/my/notebooks/proposals/#{notebook.id}/manuscript", headers: h, as: :json, params: { manuscript: elsewhere }
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", code

    patch "/api/v1/my/notebooks/proposals/#{notebook.id}/manuscript", headers: token(@one), as: :json, params: { manuscript: sending!(@one, "document.pdf", "application/pdf") }
    assert_response :not_found

    patch "/api/v1/my/notebooks/proposals/#{notebook.id}/manuscript", headers: h, as: :json, params: { manuscript: doc }
    assert_response :success
    assert_equal I18n.t("carnets.proposals.flash.manuscript_sent"), body["message"]
    assert_equal [ "manuscript_submitted", 1 ], [ notebook.reload.stage, notebook.manuscript_version ]
    assert_equal "Envoyer une nouvelle version", body.dig("notebooks", "proposals", 0, "sending", "button")

    patch "/api/v1/my/notebooks/proposals/#{notebook.id}/manuscript", headers: h, as: :json, params: { manuscript: sending!(@two, "document.pdf", "application/pdf") }
    assert_response :success
    assert_equal 2, notebook.reload.manuscript_version
  end

  test "un document d'un type inconnu est refusé" do
    notebook = proposal!
    notebook.approve_topic!
    image = sending!(@two, "avatar.png", "image/png")
    patch "/api/v1/my/notebooks/proposals/#{notebook.id}/manuscript", headers: token(@two), as: :json, params: { manuscript: image }
    assert_response :unprocessable_content
    assert_equal "invalid", code
    assert_equal "topic_approved", notebook.reload.stage
  end

  test "retirer ma proposition tant qu'elle n'est pas en mise en forme ; pas celle d'un autre" do
    notebook = proposal!
    delete "/api/v1/my/notebooks/proposals/#{notebook.id}", headers: token(@one)
    assert_response :not_found
    h = token(@two)
    delete "/api/v1/my/notebooks/proposals/#{notebook.id}", headers: h
    assert_response :success
    assert_equal I18n.t("carnets.proposals.flash.withdrawn"), body["message"]
    assert_not Notebook.exists?(notebook.id)

    in_shape = proposal!(title: "En mise en forme")
    in_shape.update_columns(stage: "in_design")
    delete "/api/v1/my/notebooks/proposals/#{in_shape.id}", headers: h
    assert_response :conflict
    assert Notebook.exists?(in_shape.id)
  end

  # ── Les sujets demandés ───────────────────────────────────────────────────

  test "demander un sujet (je vote d'office), un autre vote, les plus votées montent ; retirer son vote" do
    h2 = token(@two)
    post "/api/v1/my/notebooks/requests", headers: h2, as: :json, params: { title: "" }
    assert_response :unprocessable_content
    assert body.dig("error", "fields", "title").present?

    post "/api/v1/my/notebooks/requests", headers: h2, as: :json, params: { title: "Tailler un jeune fruitier", description: "<div>Les trois premières années.</div>" }
    assert_response :created
    size = NotebookRequest.find(body["request_id"])
    assert_equal I18n.t("carnets.requests.flash.created"), body["message"]
    post "/api/v1/my/notebooks/requests", headers: h2, as: :json, params: { title: "Les mares" }
    ponds = NotebookRequest.find(body["request_id"])

    h1 = token(@one)
    post "/api/v1/my/notebooks/requests/#{ponds.id}/vote", headers: h1
    assert_response :success
    open = body.dig("requests", "opened")
    assert_equal [ "Les mares", "Tailler un jeune fruitier" ], open.map { _1["title"] }
    assert_equal [ 2, true, false ], open.first.values_at("votes", "vote", "remove")
    assert_equal [ 1, false ], open.second.values_at("votes", "vote")
    assert_match(/\ADemandé par Two le /, open.second["requested"])
    assert_includes open.second["description_html"], "Les trois premières années."

    get "/api/v1/my/notebooks/requests", headers: h2
    assert_equal [ false, true ], body.dig("requests", "opened").map { _1["remove"] }, "ma demande votée par un autre ne se retire plus"

    delete "/api/v1/my/notebooks/requests/#{ponds.id}/vote", headers: h1
    assert_response :success
    assert_equal [ 1, 1 ], body.dig("requests", "opened").map { _1["votes"] }
    assert_equal 0, size.votes.where(member: @one.member).count
  end

  test "retirer sa demande tant que personne d'autre n'a voté ; une demande d'un autre hub est introuvable" do
    request = NotebookRequest.create!(hub: @hub, member: @two.member, title: "Les haies")
    request.vote!(@one.member)
    delete "/api/v1/my/notebooks/requests/#{request.id}", headers: token(@two)
    assert_response :conflict
    assert_equal "cannot_withdraw", code
    request.unvote!(@one.member)
    delete "/api/v1/my/notebooks/requests/#{request.id}", headers: token(@one)
    assert_response :conflict, "pas la mienne"
    delete "/api/v1/my/notebooks/requests/#{request.id}", headers: token(@two)
    assert_response :success
    assert_not NotebookRequest.exists?(request.id)

    elsewhere = NotebookRequest.create!(hub: Hub.create!(name: "Hub fictif", slug: "hub-fictif-#{SecureRandom.hex(2)}"), title: "Ailleurs")
    post "/api/v1/my/notebooks/requests/#{elsewhere.id}/vote", headers: token(@two)
    assert_response :not_found
    get "/api/v1/my/notebooks/requests", headers: token(@two)
    assert_not_includes body.dig("requests", "opened").map { _1["id"] }, elsewhere.id
  end

  test "les demandes réalisées montrent le carnet en ligne qui y répond" do
    notebook = @hub.notebooks.new(created_by: @one)
    notebook.apply({ title: "La greffe" }, pdf: fixture_file_upload("document.pdf", "application/pdf"), author_ids: [], publish: true)
    NotebookRequest.create!(hub: @hub, title: "Greffer").fulfill!(notebook)
    get "/api/v1/my/notebooks/requests", headers: token(@two)
    assert_equal [ { "id" => NotebookRequest.last.id, "title" => "Greffer", "notebook" => { "id" => notebook.id, "title" => "La greffe" } } ],
                 body.dig("requests", "done")
  end

  # ── L'atelier ─────────────────────────────────────────────────────────────

  test "l'atelier est réservé à l'équipe éditoriale ; ses cartes ne montrent que les gestes de mon rôle" do
    notebook = proposal!
    get "/api/v1/my/notebooks/workshop", headers: token(@two)
    assert_response :forbidden
    assert_equal "not_in_team", code

    NotebookTeamMember.assign!(@hub, :designer, [ @two.member.id ])
    get "/api/v1/my/notebooks/workshop", headers: token(@two)
    assert_response :success
    card = body.dig("workshop", "groups", "review").sole
    assert_equal [ notebook.id, "Sujet à valider", [] ], card.values_at("id", "state", "gestures")
    patch "/api/v1/my/notebooks/workshop/#{notebook.id}/approve_topic", headers: token(@two), as: :json
    assert_response :forbidden
    assert_equal "not_your_role", code

    get "/api/v1/my/notebooks/workshop", headers: token(@one)
    card = body.dig("workshop", "groups", "review").sole
    assert_equal %w[approve_topic decline], card["gestures"]
    assert_equal "two@example.com", card.dig("author", "email")
    assert_match(/\AProposé par Two le /, card["propose"])
  end

  test "le circuit par l'atelier : sujet validé, document validé, publié avec le PDF ; une étape dépassée répond 409" do
    notebook = proposal!
    h = token(@one)
    patch "/api/v1/my/notebooks/workshop/#{notebook.id}/approve_topic", headers: h, as: :json, params: { note: "Belle idée." }
    assert_response :success
    assert_equal I18n.t("carnets.workshop.flash.approve_topic"), body["message"]
    assert_equal [ "topic_approved", "Belle idée." ], [ notebook.reload.stage, notebook.review_note ]
    card = body.dig("workshop", "groups", "author").sole
    assert_equal I18n.t("carnets.workshop.waiting_author.topic_approved"), card["waiting"]

    patch "/api/v1/my/notebooks/workshop/#{notebook.id}/approve_topic", headers: h, as: :json
    assert_response :conflict
    assert_equal "wrong_stage", code

    notebook.submit_manuscript!(fixture_file_upload("document.pdf", "application/pdf"))
    get "/api/v1/my/notebooks/workshop", headers: h
    card = body.dig("workshop", "groups", "review").sole
    assert_equal %w[approve_manuscript request_changes decline], card["gestures"]
    assert_equal [ "document.pdf", "version 1" ], card["manuscrit"].values_at("filename", "version")
    assert card.dig("manuscrit", "download_url").present?

    patch "/api/v1/my/notebooks/workshop/#{notebook.id}/approve_manuscript", headers: h, as: :json
    assert_equal "in_design", notebook.reload.stage
    patch "/api/v1/my/notebooks/workshop/#{notebook.id}/publish", headers: h, as: :json
    assert_response :unprocessable_content
    assert_equal "pdf_required", code
    # Les octets font foi : une image annoncée « PDF » est refusée, le carnet reste en mise en forme.
    no = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "carnet.pdf", content_type: "application/pdf",
                                                  metadata: { "api_upload" => { "user_id" => @one.id, "hub_id" => @hub.id } }).signed_id
    patch "/api/v1/my/notebooks/workshop/#{notebook.id}/publish", headers: h, as: :json, params: { pdf: no }
    assert_response :unprocessable_content
    assert_equal "pdf_invalid", code
    assert_equal "in_design", notebook.reload.stage
    patch "/api/v1/my/notebooks/workshop/#{notebook.id}/publish", headers: h, as: :json, params: { pdf: sending!(@one, "document.pdf", "application/pdf") }
    assert_response :success
    assert_equal I18n.t("carnets.workshop.flash.published"), body["message"]
    assert notebook.reload.published?
    assert_equal [ { "id" => notebook.id, "title" => notebook.title, "step" => "published", "state" => "En ligne", "online" => true } ],
                 body.dig("workshop", "issues")

    patch "/api/v1/my/notebooks/workshop/#{notebook.id}/vanish", headers: h, as: :json
    assert_response :unprocessable_content
    assert_equal "unknown_step", code
  end

  test "décliner avec un mot ; une proposition d'un autre hub est introuvable" do
    notebook = proposal!
    patch "/api/v1/my/notebooks/workshop/#{notebook.id}/decline", headers: token(@one), as: :json, params: { note: "Déjà traité." }
    assert_response :success
    assert_equal [ "declined", "Déjà traité." ], [ notebook.reload.stage, notebook.decline_note ]

    other = Hub.create!(name: "Hub fictif", slug: "hub-fictif-#{SecureRandom.hex(2)}")
    elsewhere = Notebook.create!(hub: other, title: "Ailleurs", proposed_by: @two.member, stage: "topic_proposed", stage_changed_at: Time.current)
    patch "/api/v1/my/notebooks/workshop/#{elsewhere.id}/approve_topic", headers: token(@one), as: :json
    assert_response :not_found
  end

  # ── Le HTML des descriptifs ───────────────────────────────────────────────

  test "les descriptifs sortent assainis : ni script, ni gestionnaire d'événement, ni lien javascript:" do
    trap = %(<div>Planter<script>alert(1)</script><img src="x" onerror="alert(2)"><a href="javascript:alert(3)">ici</a></div>)
    notebook = @hub.notebooks.new(created_by: @one)
    notebook.apply({ title: "La greffe", description: trap }, pdf: fixture_file_upload("document.pdf", "application/pdf"), author_ids: [], publish: true)
    proposal!(title: "Les haies").update!(description: trap)
    NotebookRequest.create!(hub: @hub, member: @two.member, title: "Les mares", description: trap)

    outputs = []
    get "/api/v1/my/notebooks", headers: token(@two)
    outputs << body.dig("notebooks", "notebooks").sole["description_html"]
    get "/api/v1/my/notebooks/requests", headers: token(@two)
    outputs << body.dig("requests", "opened").sole["description_html"]
    get "/api/v1/my/notebooks/workshop", headers: token(@one)
    outputs << body.dig("workshop", "groups", "review").sole["description_html"]

    outputs.each do |html|
      assert_includes html, "Planter"
      assert_no_match(/<script|onerror|javascript:/i, html)
    end
  end

  # ── Prise d'identité ──────────────────────────────────────────────────────

  test "en prise d'identité : lire oui, proposer, voter et les gestes de l'atelier non" do
    notebook = proposal!
    request = NotebookRequest.create!(hub: @hub, member: @two.member, title: "Les haies")
    sign_in_as @one
    @one.update!(superadmin: true)
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @two.id, hub_id: @hub.id }

    get "/api/v1/my/notebooks/requests"
    assert_response :success
    assert_no_difference -> { Notebook.count } do
      post "/api/v1/my/notebooks/proposals", headers: ORIGIN, as: :json, params: { title: "En son nom" }
    end
    assert_response :forbidden
    assert_equal "impersonation_refused", code
    delete "/api/v1/my/notebooks/proposals/#{notebook.id}", headers: ORIGIN
    assert_response :forbidden
    post "/api/v1/my/notebooks/requests/#{request.id}/vote", headers: ORIGIN
    assert_response :forbidden
    post "/api/v1/my/notebooks/requests", headers: ORIGIN, as: :json, params: { title: "En son nom" }
    assert_response :forbidden
  end

  test "réservé aux membres de l'association ; un jeton sans projecto 403" do
    @two.member.member_enrollments.destroy_all
    %w[/api/v1/my/notebooks/requests /api/v1/my/notebooks/workshop].each do |path|
      get path, headers: token(@two)
      assert_response :forbidden
      assert_equal "not_a_member", code
    end
    planto = { "Authorization" => "Bearer #{ApiToken.create!(user: @one, hub: @hub, name: "p-#{SecureRandom.hex(3)}", scopes: %w[planto]).raw_token}" }
    get "/api/v1/my/notebooks/requests", headers: planto
    assert_response :forbidden
    assert_equal "insufficient_scope", code
  end
end
