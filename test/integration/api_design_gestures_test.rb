require "test_helper"

# #1159 — LA PARITÉ DES GESTES DU TRIAGE DESIGN.
#
# « L'API doit pouvoir tout faire comme un utilisateur dans l'UI » (Michael,
# 2026-09-08). Les gestes du triage — prochaine étape, passage de phase, veille,
# classement sans suite, porteurs — existaient comme contrôleurs Projecto et
# n'avaient AUCUNE porte API : mettre à jour la page « Demandes » depuis Slack
# demandait un navigateur.
#
# Ce banc ne se contente pas de vérifier qu'un endpoint répond 200. Chaque geste
# est relu DEUX FOIS — par `GET /api/v1/projects/{id}` et par l'ÉCRAN en session
# — parce que c'est la seule mesure de la parité qui compte : un geste d'API qui
# écrit dans un coin que l'écran ne lit pas n'a pas fait le geste de l'écran.
class ApiDesignGesturesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    @admin = users(:one)   # admin du hub : membre de fait de tout
    @membre = users(:two)  # membre ordinaire du hub

    Membership.find_or_create_by!(user: @admin, hub: @hub).update!(role: "admin")
    Membership.find_or_create_by!(user: @membre, hub: @hub).update_column(:role, "member")
    # L'écran « Demandes » est la lentille de coordination : elle se lit avec le
    # grant. C'est par lui qu'on relit, à l'écran, ce que l'API vient d'écrire.
    InterfaceGrant.find_or_create_by!(user: @admin, hub: @hub, interface: "conceptio")

    # `invite_only` À DESSEIN : c'est le seul régime où coordination et
    # appartenance se distinguent. Sur un `all_access`, tout membre du hub entre
    # déjà — un test y prouverait la mauvaise chose.
    @design = creer_design("Jardin-forêt du Coteau", phase: "offer")
    @design.project_memberships.find_or_create_by!(user: @membre)

    @auth = jeton(@admin)
    @auth_membre = jeton(@membre)

    # La coordinatrice : porteuse du grant `conceptio`, membre d'AUCUN projet.
    @coordinatrice = User.create!(email_address: "coord-1159@exemple.be", password: "password",
                                 first_name: "Colette", last_name: "Coordination")
    Membership.create!(user: @coordinatrice, hub: @hub, role: "member")
    InterfaceGrant.create!(user: @coordinatrice, hub: @hub, interface: "conceptio")
    @auth_coord = jeton(@coordinatrice)

    @ailleurs = Project.create!(hub: @autre_hub, name: "Chantier catalan", kind: "design",
                                creator: @admin, design_phase: "offer")
  end

  # ── Auth, scope, isolation : la même grille sur CHAQUE nouvelle route ───────

  # Les cinq portes ouvertes par #1159, décrites une fois et éprouvées en boucle :
  # un test par route recopié cinq fois aurait laissé la sixième sans garde.
  def routes_du_triage(project)
    [
      [ :post,   "/api/v1/projects/#{project.id}/phase_transitions", { to_phase: "pre_design" } ],
      [ :post,   "/api/v1/projects/#{project.id}/design_hold",       {} ],
      [ :delete, "/api/v1/projects/#{project.id}/design_hold",       {} ],
      [ :post,   "/api/v1/projects/#{project.id}/design_outcome",    { outcome: "declined" } ],
      [ :delete, "/api/v1/projects/#{project.id}/design_outcome",    {} ],
      [ :post,   "/api/v1/projects/#{project.id}/holders",           { contact_id: contact.id } ],
      [ :delete, "/api/v1/projects/#{project.id}/holders/1",         {} ]
    ]
  end

  test "chaque geste exige un jeton" do
    routes_du_triage(@design).each do |verbe, chemin, params|
      public_send(verbe, chemin, params: params)
      assert_response :unauthorized, "#{verbe.upcase} #{chemin} doit refuser sans jeton"
    end
  end

  test "chaque geste exige le scope projecto" do
    planto = { "Authorization" => "Bearer #{ApiToken.create!(user: @admin, hub: @hub, name: 'p', scopes: %w[planto]).raw_token}" }

    routes_du_triage(@design).each do |verbe, chemin, params|
      public_send(verbe, chemin, params: params, headers: planto)
      assert_response :forbidden, "#{verbe.upcase} #{chemin} doit refuser un jeton sans projecto"
      assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    end
  end

  # ISC-4 — l'isolation inter-hubs, route par route. Un projet d'un autre hub
  # n'existe pas : jamais 403, qui confirmerait son existence.
  test "ISC-4 : chaque geste rend 404 sur un projet d'un autre hub" do
    routes_du_triage(@ailleurs).each do |verbe, chemin, params|
      public_send(verbe, chemin, params: params, headers: @auth)
      assert_response :not_found, "#{verbe.upcase} #{chemin} doit répondre 404 hors du hub"
    end
    assert_equal "offer", @ailleurs.reload.design_phase, "rien n'a bougé dans l'autre hub"
    assert_nil @ailleurs.design_outcome
  end

  test "un projet qui n'est pas un design n'a pas ces gestes" do
    cercle = Project.create!(hub: @hub, name: "Cercle", kind: "circle", creator: @admin)
    post "/api/v1/projects/#{cercle.id}/design_hold", headers: @auth
    assert_response :not_found
  end

  # ── Lecture : la fiche design complète ─────────────────────────────────────

  test "le bloc design rend TOUT ce que lit le triage" do
    contact_porteur = contact(nom: "Dupont")
    ProjectHolder.create!(project: @design, contact: contact_porteur, primary: true, position: 0)
    @design.update!(design_next_step: "Relancer le client", design_area_m2: 2500.5,
                    design_received_on: Date.new(2026, 3, 1), design_planted_on: Date.new(2026, 11, 15))
    devis(version: 1, status: "draft")
    dernier = devis(version: 2, status: "sent", sent_on: Date.new(2026, 8, 10))

    get "/api/v1/projects/#{@design.id}", headers: @auth
    assert_response :success
    bloc = JSON.parse(response.body).dig("project", "design")

    assert_equal "offer", bloc["phase"]
    assert_equal "2026-03-01", bloc["received_on"]
    assert_equal "Relancer le client", bloc["next_step"]
    assert_equal "2500.5", bloc["area_m2"].to_s
    assert_equal "2026-11-15", bloc["planted_on"]
    assert_nil bloc["on_hold_since"]
    assert_nil bloc["outcome"]
    assert_nil bloc["closed_on"]

    assert_equal [ contact_porteur.id ], bloc["holders"].map { |h| h["contact_id"] }
    assert_equal "Dupont", bloc["holders"].first["name"]
    assert_equal true, bloc["holders"].first["primary"]

    # LA VERSION LA PLUS HAUTE, comme la pastille de l'écran « Demandes ».
    assert_equal 2, bloc.dig("latest_quote", "version")
    assert_equal "sent", bloc.dig("latest_quote", "status")
    assert_equal "2026-08-10", bloc.dig("latest_quote", "sent_on")
    assert_equal dernier.recording.id, bloc.dig("latest_quote", "id")
  end

  # `design_received_date` : la saisie prime, `created_at` dépanne — l'écran ne
  # lit jamais une case vide, l'API non plus.
  test "received_on n'est jamais nul, même sans saisie" do
    get "/api/v1/projects/#{@design.id}", headers: @auth
    assert_equal @design.created_at.to_date.to_s, JSON.parse(response.body).dig("project", "design", "received_on")
  end

  test "sans devis, latest_quote vaut null plutôt que d'être absent" do
    get "/api/v1/projects/#{@design.id}", headers: @auth
    bloc = JSON.parse(response.body).dig("project", "design")
    assert bloc.key?("latest_quote")
    assert_nil bloc["latest_quote"]
  end

  test "le bloc design apparaît aussi dans la liste" do
    get "/api/v1/projects", headers: @auth
    ligne = JSON.parse(response.body)["projects"].find { |p| p["id"] == @design.id }
    assert_equal "offer", ligne.dig("design", "phase")
    assert ligne["design"].key?("holders")
  end

  # ── Filtre : reconstituer la page « Demandes » ─────────────────────────────

  test "design_phase filtre la liste sur les phases demandées" do
    chantier = creer_design("En travaux", phase: "implementation")

    get "/api/v1/projects", params: { design_phase: "reception,offer" }, headers: @auth
    assert_response :success
    ids = JSON.parse(response.body)["projects"].map { |p| p["id"] }
    assert_includes ids, @design.id
    assert_not_includes ids, chantier.id
  end

  # Un design importé sans phase EST une demande en Réception : c'est déjà la
  # lecture du scope `design_requests` et de l'écran qui en dérive.
  test "reception ramasse aussi les designs sans phase" do
    legacy = creer_design("Import legacy", phase: "offer")
    legacy.update_columns(design_phase: nil)

    get "/api/v1/projects", params: { design_phase: "reception" }, headers: @auth
    assert_includes JSON.parse(response.body)["projects"].map { |p| p["id"] }, legacy.id
  end

  test "une phase inconnue est refusée, jamais ignorée" do
    get "/api/v1/projects", params: { design_phase: "offer,co-gestion" }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "design_phase_unknown", JSON.parse(response.body).dig("error", "code")
  end

  test "design_dropped rend les demandes classées sans suite" do
    @design.drop_design!(outcome: "no_reply", note: "Silence depuis mars")

    get "/api/v1/projects", params: { design_dropped: "true" }, headers: @auth
    assert_response :success
    ligne = JSON.parse(response.body)["projects"].find { |p| p["id"] == @design.id }
    assert ligne, "un projet classé sans suite doit se retrouver"
    assert_equal "no_reply", ligne.dig("design", "outcome")

    # …et il n'est plus dans la liste vivante.
    get "/api/v1/projects", headers: @auth
    assert_not_includes JSON.parse(response.body)["projects"].map { |p| p["id"] }, @design.id
  end

  # #1059 — la coordinatrice voit par le GRANT ce que l'écran lui montre : sans
  # cet élargissement, sa liste filtrée serait vide là où sa page en montre deux.
  test "la coordinatrice retrouve par le filtre les demandes de son écran" do
    get "/api/v1/projects", params: { design_phase: "reception,offer" }, headers: @auth_coord
    assert_response :success
    assert_includes JSON.parse(response.body)["projects"].map { |p| p["id"] }, @design.id
  end

  # ISC-952 tient sur LA LISTE : le grant ouvre la lentille du design (le filtre
  # ci-dessus), jamais `GET /projects` nu — c'est la contre-épreuve de
  # l'élargissement.
  #
  # #1170 — le DÉTAIL, lui, répond 200 depuis le 2026-09-09, et pas à cause du
  # grant : parce que tout membre du hub lit tout projet de son hub. `writable`
  # dit que la frontière d'écriture, elle, n'a pas bougé.
  test "ISC-952 : le grant n'élargit pas la liste nue" do
    get "/api/v1/projects", headers: @auth_coord
    assert_not_includes JSON.parse(response.body)["projects"].map { |p| p["id"] }, @design.id

    get "/api/v1/projects/#{@design.id}", headers: @auth_coord
    assert_response :success
    assert_equal false, JSON.parse(response.body).dig("project", "writable")
  end

  # ── Champs du design : exactement les droits de Projects::DesignsController ─

  test "un membre du projet écrit les trois champs du design" do
    patch "/api/v1/projects/#{@design.id}",
          params: { design_next_step: "Chiffrer", design_received_on: "2026-02-02", design_area_m2: "1800" },
          headers: @auth_membre
    assert_response :success

    @design.reload
    assert_equal "Chiffrer", @design.design_next_step
    assert_equal Date.new(2026, 2, 2), @design.design_received_on
    assert_equal 1800, @design.design_area_m2
  end

  # 2026-10-24 (Michael) — le montant du devis se saisit toujours, même sans
  # offre du Designer : même porte que les autres champs du chantier.
  test "un membre du projet écrit le montant du devis, rendu dans le bloc design" do
    patch "/api/v1/projects/#{@design.id}", params: { design_quote_euros: "4250,50" }, headers: @auth_membre
    assert_response :success
    assert_equal 425_050, @design.reload.design_quote_cents
    assert_equal 425_050, JSON.parse(response.body).dig("project", "design", "quote_cents")
  end

  test "la coordinatrice note la prochaine étape sans être membre" do
    patch "/api/v1/projects/#{@design.id}", params: { design_next_step: "Décidé en réunion" }, headers: @auth_coord
    assert_response :success
    assert_equal "Décidé en réunion", @design.reload.design_next_step
  end

  # Jamais un 200 sur une écriture ignorée : un `permit` qui laisse tomber la clé
  # rendrait un succès satisfait sur un champ qui n'a pas bougé.
  test "la coordinatrice est refusée EXPLICITEMENT sur les autres champs" do
    patch "/api/v1/projects/#{@design.id}",
          params: { design_next_step: "ok", design_area_m2: "999" }, headers: @auth_coord
    assert_response :forbidden
    corps = JSON.parse(response.body)
    assert_equal "coordination_read_only", corps.dig("error", "code")
    assert_includes corps.dig("error", "fields"), "design_area_m2"

    @design.reload
    assert_nil @design.design_area_m2
    assert_equal "", @design.design_next_step, "un refus n'écrit rien du tout"
  end

  test "la coordinatrice ne renomme pas non plus le projet" do
    patch "/api/v1/projects/#{@design.id}", params: { name: "Renommé sans droit" }, headers: @auth_coord
    assert_response :forbidden
    assert_equal "Jardin-forêt du Coteau", @design.reload.name
  end

  # ── Une seule porte pour la phase ──────────────────────────────────────────

  test "design_phase en attribut brut est refusé : la phase se franchit" do
    patch "/api/v1/projects/#{@design.id}", params: { design_phase: "implementation" }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "use_phase_transitions", JSON.parse(response.body).dig("error", "code")
    assert_equal "offer", @design.reload.design_phase
  end

  test "la phase reste posable à la CRÉATION, où elle n'a rien à historiser" do
    post "/api/v1/projects", params: { name: "Neuf", kind: "design", design_phase: "pre_design" }, headers: @auth
    assert_response :created
    assert_equal "pre_design", Project.find(JSON.parse(response.body)["project"]["id"]).design_phase
  end

  test "un design créé par l'API naît avec son outil « Conception »" do
    post "/api/v1/projects", params: { name: "Neuf", kind: "design", tools: %w[todoset] }, headers: @auth
    assert_response :created
    projet = Project.find(JSON.parse(response.body)["project"]["id"])
    assert_equal "Concept", projet.tools.find_by!(kind: "plan").root_recording.recordable_type
  end

  # ── Transition de phase ────────────────────────────────────────────────────

  test "la transition compose l'historique, l'événement et le gabarit" do
    gabarit_de_phase("pre_design", taches: [ "Visiter le terrain" ])

    assert_difference -> { @design.recordings.where(recordable_type: "PhaseTransition").count }, 1 do
      post "/api/v1/projects/#{@design.id}/phase_transitions",
           params: { to_phase: "pre_design", note: "Offre acceptée" }, headers: @auth
    end
    assert_response :created
    assert_equal "pre_design", JSON.parse(response.body).dig("project", "design", "phase")

    # La dénormalisation suit sur la spine, par construction.
    assert_equal "pre_design", @design.reload.design_phase

    transition = @design.recordings.find_by(recordable_type: "PhaseTransition").recordable
    assert_equal "offer", transition.from_phase
    assert_equal "pre_design", transition.to_phase
    assert_equal "Offre acceptée", transition.note

    # L'événement d'activité : sans lui, la fiche saute une phase sans dire par qui.
    assert transition.recording.events.exists?(action: "created", actor: @admin),
           "la transition doit être inscrite à l'activité"

    # Le gabarit de la phase, appliqué à l'entrée.
    liste = @design.recordings.active.where(recordable_type: "Todolist")
                   .find_by(title: Project.design_phase_label("pre_design"))
    assert liste, "le gabarit de la phase doit être appliqué"
    assert_equal [ "Visiter le terrain" ], liste.children.active.map(&:title)
  end

  test "une phase inconnue rend 422 et ne compose rien" do
    assert_no_difference -> { Recording.where(recordable_type: "PhaseTransition").count } do
      post "/api/v1/projects/#{@design.id}/phase_transitions", params: { to_phase: "vacances" }, headers: @auth
    end
    assert_response :unprocessable_content
    assert_equal "offer", @design.reload.design_phase
  end

  test "to_phase est obligatoire" do
    post "/api/v1/projects/#{@design.id}/phase_transitions", headers: @auth
    assert_response :bad_request
    assert_equal "param_missing", JSON.parse(response.body).dig("error", "code")
  end

  # Le passage de phase EST un geste de coordination (#1059, ISC-950) : c'est la
  # décision qu'on prend en réunion sur un chantier dont on n'est pas membre.
  test "la coordinatrice fait passer une phase" do
    post "/api/v1/projects/#{@design.id}/phase_transitions", params: { to_phase: "pre_design" }, headers: @auth_coord
    assert_response :created
    assert_equal "pre_design", @design.reload.design_phase
  end

  # ── Veille ─────────────────────────────────────────────────────────────────

  test "mettre en veille, puis réveiller — sans jamais toucher la phase" do
    post "/api/v1/projects/#{@design.id}/design_hold",
         params: { reason: "Permis en attente", since: "2026-07-01" }, headers: @auth
    assert_response :success
    bloc = JSON.parse(response.body).dig("project", "design")
    assert_equal "2026-07-01", bloc["on_hold_since"]
    assert_equal "Permis en attente", bloc["on_hold_reason"]
    assert_equal "offer", bloc["phase"], "la veille est un drapeau À CÔTÉ de la phase"

    # Relu par la porte de lecture : un geste qui n'est pas relisible n'a rien fait.
    get "/api/v1/projects/#{@design.id}", headers: @auth
    assert_equal "2026-07-01", JSON.parse(response.body).dig("project", "design", "on_hold_since")

    delete "/api/v1/projects/#{@design.id}/design_hold", headers: @auth
    assert_response :success
    assert_nil JSON.parse(response.body).dig("project", "design", "on_hold_since")
    assert_nil @design.reload.design_on_hold_reason, "un chantier qui repart ne traîne pas sa raison"
    assert_equal "offer", @design.design_phase
  end

  test "la veille prend aujourd'hui par défaut" do
    post "/api/v1/projects/#{@design.id}/design_hold", headers: @auth
    assert_response :success
    assert_equal Date.current, @design.reload.design_on_hold_since
  end

  # ── Classement sans suite ──────────────────────────────────────────────────

  test "classer sans suite écrit le motif AVANT d'archiver, et l'écran le montre" do
    post "/api/v1/projects/#{@design.id}/design_outcome",
         params: { outcome: "declined", note: "Budget refusé", on: "2026-08-20" }, headers: @auth
    assert_response :success

    @design.reload
    assert_equal "declined", @design.design_outcome
    assert_equal "Budget refusé", @design.design_outcome_note
    assert_equal Date.new(2026, 8, 20), @design.design_closed_on
    assert_equal "archived", @design.status

    # PREUVE DE PARITÉ — le même état, lu par l'ÉCRAN. C'est ce que
    # `PATCH status=archived` ne faisait PAS : le projet sortait des en-cours
    # sans jamais apparaître ici, et l'information était perdue en silence.
    connecter(@admin)
    get conceptio_requests_path
    assert_response :success
    assert_select "[data-testid=dropped-row] [data-testid=dropped-name]", text: @design.name
    assert_select "[data-testid=request-row]", count: 0

    # …et la reprise le remet dans sa section de phase, exactement là où il était.
    delete "/api/v1/projects/#{@design.id}/design_outcome", headers: @auth
    assert_response :success
    @design.reload
    assert_nil @design.design_outcome
    assert_equal "active", @design.status
    assert_equal "offer", @design.design_phase

    connecter(@admin)
    get conceptio_requests_path
    assert_select "[data-testid=requests-section-offer] [data-testid=request-row]", count: 1
    assert_select "[data-testid=dropped-row]", count: 0
  end

  test "un chantier commencé ne se classe pas sans suite" do
    chantier = creer_design("En mise en œuvre", phase: "implementation")

    post "/api/v1/projects/#{chantier.id}/design_outcome", params: { outcome: "declined" }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "not_a_request", JSON.parse(response.body).dig("error", "code")
    assert_equal "active", chantier.reload.status
  end

  test "un motif de classement inconnu est refusé" do
    post "/api/v1/projects/#{@design.id}/design_outcome", params: { outcome: "oublie" }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "active", @design.reload.status
  end

  test "outcome est obligatoire" do
    post "/api/v1/projects/#{@design.id}/design_outcome", headers: @auth
    assert_response :bad_request
  end

  # ── Porteurs ───────────────────────────────────────────────────────────────

  test "poser un porteur, puis le retirer" do
    premier = contact(nom: "Premier")
    second = contact(nom: "Second")

    post "/api/v1/projects/#{@design.id}/holders", params: { contact_id: premier.id }, headers: @auth
    assert_response :created
    porteurs = JSON.parse(response.body).dig("project", "design", "holders")
    assert_equal true, porteurs.first["primary"], "le premier porteur est le porteur principal"
    assert_equal 0, porteurs.first["position"]

    post "/api/v1/projects/#{@design.id}/holders", params: { contact_id: second.id }, headers: @auth
    assert_response :created
    porteurs = JSON.parse(response.body).dig("project", "design", "holders")
    assert_equal [ true, false ], porteurs.map { |h| h["primary"] }
    assert_equal 1, porteurs.last["position"]

    id_a_retirer = porteurs.last["id"]
    delete "/api/v1/projects/#{@design.id}/holders/#{id_a_retirer}", headers: @auth
    assert_response :success
    assert_equal [ premier.id ], JSON.parse(response.body).dig("project", "design", "holders").map { |h| h["contact_id"] }
  end

  test "un porteur déjà là est nommé, pas rendu en invalid" do
    deja = contact(nom: "Deja")
    ProjectHolder.create!(project: @design, contact: deja, primary: true, position: 0)

    post "/api/v1/projects/#{@design.id}/holders", params: { contact_id: deja.id }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "already_there", JSON.parse(response.body).dig("error", "code")
    assert_equal 1, @design.project_holders.count
  end

  test "un contact d'un autre hub n'existe pas pour ce projet" do
    etranger = Contact.create!(hub: @autre_hub, kind: "person", first_name: "Cat", last_name: "Alan")

    post "/api/v1/projects/#{@design.id}/holders", params: { contact_id: etranger.id }, headers: @auth
    assert_response :not_found
    assert_equal 0, @design.project_holders.count
  end

  test "retirer un porteur qui n'est pas de ce projet rend 404" do
    autre_design = creer_design("Autre", phase: "offer")
    porteur = ProjectHolder.create!(project: autre_design, contact: contact(nom: "Ailleurs"), primary: true, position: 0)

    delete "/api/v1/projects/#{@design.id}/holders/#{porteur.id}", headers: @auth
    assert_response :not_found
    assert porteur.reload.persisted?
  end

  # Désigner un porteur n'est PAS un geste de coordination : c'est un fait du
  # chantier, écrit par ses membres.
  test "la coordinatrice ne pose pas de porteur" do
    post "/api/v1/projects/#{@design.id}/holders", params: { contact_id: contact.id }, headers: @auth_coord
    assert_response :forbidden
    assert_equal "coordination_read_only", JSON.parse(response.body).dig("error", "code")
    assert_equal 0, @design.project_holders.count
  end

  # ── Spec ───────────────────────────────────────────────────────────────────

  test "chaque nouvelle route est publiée dans l'OpenAPI" do
    get "/api/v1/openapi", headers: @auth
    assert_response :success
    spec = JSON.parse(response.body)

    assert spec["paths"]["/projects/{project_id}/phase_transitions"]["post"]
    assert spec["paths"]["/projects/{project_id}/design_hold"]["post"]
    assert spec["paths"]["/projects/{project_id}/design_hold"]["delete"]
    assert spec["paths"]["/projects/{project_id}/design_outcome"]["post"]
    assert spec["paths"]["/projects/{project_id}/design_outcome"]["delete"]
    assert spec["paths"]["/projects/{project_id}/holders"]["post"]
    assert spec["paths"]["/projects/{project_id}/holders/{id}"]["delete"]

    # Le résumé du PATCH doit dire ce que la route accepte RÉELLEMENT — c'est
    # lui qui taisait `design_phase` tout en l'acceptant.
    patch_summary = spec.dig("paths", "/projects/{id}", "patch", "summary")
    assert_match "use_phase_transitions", patch_summary
    noms = spec.dig("paths", "/projects/{id}", "patch", "parameters").map { |p| p["name"] }
    assert_equal %w[design_area_m2 design_next_step design_received_on], (noms & %w[design_next_step design_received_on design_area_m2]).sort
    assert_not_includes noms, "design_phase"

    # Et le bloc design du schéma rend bien tout ce que la lecture promet.
    proprietes = spec.dig("components", "schemas", "Project", "properties", "design", "properties").keys
    assert_equal %w[area_m2 closed_on holders kind latest_quote next_step on_hold_reason on_hold_since
                    outcome outcome_note phase planted_on project_type quote_cents received_on].sort,
                 proprietes.sort
  end

  private

  def jeton(user)
    { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: @hub, name: "t-#{user.id}", scopes: %w[projecto]).raw_token}" }
  end

  def creer_design(nom, phase:)
    Project.create!(hub: @hub, name: nom, kind: "design", creator: @admin,
                    access: "invite_only", design_phase: phase)
  end

  def contact(nom: "Porteur")
    Contact.create!(hub: @hub, kind: "person", first_name: nil, last_name: nom)
  end

  def devis(version:, status:, sent_on: nil)
    Recording.compose!(bucket: @design, creator: @admin, title: "Devis v#{version}",
                       recordable: Quote.new(version: version, status: status, sent_on: sent_on, vat_rate: "21"))
             .recordable
  end

  # Le gabarit d'une phase : la todolist du PROJET TEMPLATE design du hub qui
  # porte le nom de la phase. C'est tout — le gabarit s'édite comme n'importe
  # quel projet template, zéro modèle neuf.
  def gabarit_de_phase(phase, taches:)
    template = Project.create!(hub: @hub, name: "Gabarit design", kind: "design",
                               creator: @admin, is_template: true)
    liste = Recording.compose!(bucket: template, creator: @admin, recordable: Todolist.new,
                               title: Project.design_phase_label(phase))
    taches.each_with_index do |titre, i|
      Recording.compose!(bucket: template, creator: @admin, parent: liste,
                         recordable: Todo.new, title: titre, position: i)
    end
    template
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end
end
