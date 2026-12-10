require "test_helper"

# v2 : les « Types d'activité » de l'Academy (`GET /api/v1/my/academy/types`,
# `/types/:id`, `/types/:id/workflow`), pour l'écran React `/app/academy/types`.
# Les lectures des écrans v1 `/academio/types` (liste, fiche) et
# `/academio/types/:id/workflow`, la même garde (le grant `academio` dans le
# hub courant), et rien d'un autre hub. Les écritures passent par
# `PATCH`/`DELETE /api/v1/academio/types/:id`, depuis l'écran (cookie, même origine).
class ApiMyAcademyTypesTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "academio") { |g| g.granted_by = @moi }
    @type = @hub.training_types.create!(name: "Taille", color: "#EF4444", description: "<p>Tailler <b>les</b> fruitiers</p>",
                                        default_categories: "Participation | 95 | 30 | \nTarif réduit | 60 | | 4",
                                        default_packs: "Duo | 170 | 50")
    @autre_type = @hub.training_types.create!(name: "Greffe", color: "#22C55E")
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def session!(nom, type: @type, statut: "planned", membre: true)
    projet = Project.create!(hub: @hub, name: nom, kind: "academy", academy_status: statut, registration_mode: "closed",
                             creator: @moi, access: "invite_only", training_type: type)
    projet.project_memberships.create!(user: membre ? @moi : users(:two))
    projet
  end

  def lire(chemin, cle)
    get chemin
    assert_response :success
    JSON.parse(response.body).fetch(cle)
  end

  def auth_for(user, scopes)
    token = ApiToken.create!(user: user, hub: @hub, name: "test", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  test "le catalogue : par nom, couleur nommée, prix de base, résumé du gabarit, sessions à venir, étapes" do
    session!("Taille d'hiver")
    session!("Taille faite", statut: "done")
    session!("Taille annulée", statut: "cancelled")
    @type.workflow_steps.create!(title: "Publier", phase: "publish", anchor: "published", offset_days: 0, at_time: "09:00")

    c = lire("/api/v1/my/academy/types", "academy_types")
    assert_equal %w[Greffe Taille], c["types"].map { |t| t["nom"] }
    taille = c["types"].last
    assert_equal "#EF4444", taille["couleur"]
    assert_equal "Rouge", taille["couleur_nom"]
    assert_equal "Tailler les fruitiers", taille["description"], "le HTML importé est retiré, comme en v1"
    assert_equal({ "libelle" => "Participation", "prix_cents" => 9500, "acompte_cents" => 3000 }, taille["prix_base"])
    assert_equal "2 tarifs · 1 pack", taille["resume"]
    assert_equal 1, taille["a_venir"], "ni faites ni annulées"
    assert_equal 1, taille["etapes"]
    assert_equal "/app/academy/types/#{@type.id}", taille["url"]
    assert_equal "/app/academy/types/#{@type.id}/workflow", taille["url_workflow"]
    greffe = c["types"].first
    assert_nil greffe["prix_base"]
    assert_equal "Gabarit vide", greffe["resume"]
    assert_equal "/app/academy/types/new", c.dig("actions", "ajouter_type")
    assert_equal "/app/academy/types", c["sous_onglets"].find { |o| o["cle"] == "types" }["url"]
  end

  test "à venir ne compte que les sessions que je peux ouvrir (simple membre du hub)" do
    session!("Session fermée", membre: false)
    memberships(:one_wallonie).update_column(:role, "member")
    taille = lire("/api/v1/my/academy/types", "academy_types")["types"].find { |t| t["id"] == @type.id }
    assert_equal 0, taille["a_venir"]
  end

  test "la fiche : le gabarit complet, les tarifs, les packs, les emails, le modèle de coûts, le prix de la suppression" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Fanny", last_name: "Exemple", email: "fanny@exemple.org")
    @type.update!(trainer_ids: [ contact.id ], email_settings: { "feedback" => "0" }, notes: "<p>Prévoir des <em>sécateurs</em></p>",
                  registration_question: "Ton verger ?", registration_question_required: true, website_url: "https://www.semisto.org/taille")
    session!("Taille d'hiver")
    session!("Taille faite", statut: "done")

    f = lire("/api/v1/my/academy/types/#{@type.id}", "academy_type")
    assert_equal "Taille", f["nom"]
    assert_includes f["notes"], "<em>sécateurs</em>"
    assert_equal({ "texte" => "Ton verger ?", "obligatoire" => true }, f["question"])
    assert_equal "https://www.semisto.org/taille", f["site_web"]
    assert_equal TrainingType::COLORS.size, f["couleurs"].size
    assert_equal({ "hex" => "#EF4444", "nom" => "Rouge" }, f["couleurs"].first)
    assert_equal [ { "libelle" => "Participation", "prix_cents" => 9500, "acompte_cents" => 3000, "places" => nil },
                   { "libelle" => "Tarif réduit", "prix_cents" => 6000, "acompte_cents" => nil, "places" => 4 } ], f["tarifs"]
    assert_equal [ { "nom" => "Duo", "prix_cents" => 17000, "acompte_cents" => 5000 } ], f["packs"]
    assert_equal [ contact.id ], f["formateurs"]
    assert_includes f["formateurs_proposables"], { "id" => contact.id, "nom" => contact.display_name }
    assert_equal TrainingType::EMAIL_KINDS, f["emails"].map { |e| e["cle"] }
    assert_equal false, f["emails"].find { |e| e["cle"] == "feedback" }["actif"]
    assert_equal true, f["emails"].find { |e| e["cle"] == "confirmation" }["actif"]
    assert_equal false, f.dig("modele_couts", "renseigne")
    assert_equal 2, f["sessions_rattachees"], "les sessions actives du hub qui portent le type, comme la confirmation v1"
    assert_equal "/app/academy/types/#{@type.id}/couts", f.dig("liens", "modele_couts")
    assert_not f.fetch("liens").key?("edition_v1"), "plus de renvoi vers l'écran v1"
  end

  test "le workflow : six phases, les étapes et leurs actions, les emails déjà en place" do
    step = @type.workflow_steps.create!(title: "Infos pratiques", phase: "before", anchor: "first_day", offset_days: -7, at_time: "09:00")
    step.actions.create!(kind: "email", title: "Infos", subject: "On se voit", body: "<p>Bonjour</p>", recipients: %w[participants])
    @type.update!(email_settings: { "balance" => "0" })

    w = lire("/api/v1/my/academy/types/#{@type.id}/workflow", "academy_workflow")
    assert_equal %w[prepare publish before during after close], w["phases"].map { |p| p["cle"] }
    avant = w["phases"].find { |p| p["cle"] == "before" }
    assert_equal "Avant", avant["libelle"]
    etape = avant["etapes"].sole
    assert_equal "Infos pratiques", etape["titre"]
    assert_equal "J-7 · 9h", etape["moment"]
    assert_equal "7 jours avant la 1re journée, à 9h", etape["moment_phrase"]
    assert_equal [ { "id" => step.actions.first.id, "genre" => "email", "genre_libelle" => "Email", "titre" => "Infos" } ],
                 etape["actions"].map { |a| a.slice("id", "genre", "genre_libelle", "titre") }
    assert_not etape.key?("url_v1"), "plus de renvoi vers l'éditeur v1"
    solde = avant["deja_en_place"].find { |e| e["cle"] == "balance" }
    assert_equal false, solde["actif"]
    rappel = avant["deja_en_place"].find { |e| e["cle"] == "reminder" }
    assert rappel["remplace"], "l'email du workflow aux participant·es remplace le rappel J-7"
  end

  test "l'écran écrit par l'API existante : tarifs en lignes, formateurs vidés, emails, couleur" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Fanny", last_name: "Exemple", email: "fanny@exemple.org")
    @type.update!(trainer_ids: [ contact.id ])
    patch "/api/v1/academio/types/#{@type.id}", headers: ORIGINE, as: :json, params: {
      name: "Taille d'hiver", color: "#3B82F6", default_categories: "Participation | 120 | 40 | 12\nTarif réduit | 80,5 | |",
      default_packs: "", trainer_ids: [], email_settings: { feedback: false, reminder: true }
    }
    assert_response :success
    @type.reload
    assert_equal "Taille d'hiver", @type.name
    assert_equal "#3B82F6", @type.color
    assert_equal [ 12_000, 8050 ], @type.default_categories.map { |c| c[:price_cents] }
    assert_empty @type.default_packs
    assert_empty @type.trainer_ids, "zéro formateur se pose (le champ caché v1)"
    assert_not @type.email_enabled?("feedback")
  end

  # Les règles que prouvait la page v1 `academio/types#edit` (aujourd'hui redirigée vers cette fiche) :
  # ce que l'écran écrit, il le relit tel quel.
  test "le gabarit complet s'enregistre et se relit : catégories, packs, formateur·rices, prix en centimes" do
    formatrice = @hub.contacts.create!(kind: "person", first_name: "Iris", last_name: "Exemple", email: "iris@exemple.org")
    patch "/api/v1/academio/types/#{@type.id}", headers: ORIGINE, as: :json, params: {
      name: "Stage d'initiation", default_categories: "Adulte | 120 | 30 | 12\nEnfant | 60 | 15 | 8",
      default_packs: "Week-end | 240 | 60", trainer_ids: [ formatrice.id ]
    }
    assert_response :success
    @type.reload
    assert_equal 2, @type.default_categories.size
    assert_equal 12_000, @type.default_categories.first[:price_cents]
    assert_equal 24_000, @type.default_packs.first[:price_cents]
    assert_equal [ formatrice.id ], @type.trainer_ids

    f = lire("/api/v1/my/academy/types/#{@type.id}", "academy_type")
    assert_equal [ 12_000, 6000 ], f["tarifs"].map { |t| t["prix_cents"] }
    assert_equal [ 8, 12 ].sort, f["tarifs"].filter_map { |t| t["places"] }.sort
    assert_equal [ { "nom" => "Week-end", "prix_cents" => 24_000, "acompte_cents" => 6000 } ], f["packs"]
    assert_equal [ formatrice.id ], f["formateurs"]
  end

  test "les quatre emails automatiques du type se règlent un par un et se relisent" do
    patch "/api/v1/academio/types/#{@type.id}", headers: ORIGINE, as: :json,
          params: { name: @type.name, email_settings: { confirmation: true, reminder: false, balance: true, feedback: false } }
    assert_response :success
    @type.reload
    assert @type.email_enabled?("confirmation")
    assert_not @type.email_enabled?("reminder")
    assert @type.email_enabled?("balance")
    assert_not @type.email_enabled?("feedback")
    actifs = lire("/api/v1/my/academy/types/#{@type.id}", "academy_type")["emails"].to_h { |e| [ e["cle"], e["actif"] ] }
    assert_equal({ "confirmation" => true, "reminder" => false, "balance" => true, "feedback" => false }, actifs.slice(*%w[confirmation reminder balance feedback]))
  end

  test "la question libre de l'inscription se normalise (espaces) et se relit, obligatoire ou non" do
    patch "/api/v1/academio/types/#{@type.id}", headers: ORIGINE, as: :json,
          params: { registration_question: "  Ton   métier ?  ", registration_question_required: true }
    assert_response :success
    @type.reload
    assert_equal "Ton métier ?", @type.registration_question
    assert @type.registration_question_required
    assert_equal({ "texte" => "Ton métier ?", "obligatoire" => true }, lire("/api/v1/my/academy/types/#{@type.id}", "academy_type")["question"])
  end

  test "la page web du type s'enregistre sans ses espaces, et seule une adresse http(s) est acceptée" do
    patch "/api/v1/academio/types/#{@type.id}", headers: ORIGINE, as: :json, params: { website_url: "  https://semisto.org/greffe  " }
    assert_response :success
    assert_equal "https://semisto.org/greffe", @type.reload.website_url
    assert_equal "https://semisto.org/greffe", lire("/api/v1/my/academy/types/#{@type.id}", "academy_type")["site_web"]

    [ "javascript:alert(1)", "semisto.org" ].each do |refusee|
      patch "/api/v1/academio/types/#{@type.id}", headers: ORIGINE, as: :json, params: { website_url: refusee }
      assert_response :unprocessable_content, refusee
      assert_equal "https://semisto.org/greffe", @type.reload.website_url
    end
  end

  test "les notes du type s'enregistrent en texte riche et se relisent" do
    patch "/api/v1/academio/types/#{@type.id}", headers: ORIGINE, as: :json, params: { notes: "<p>Prévoir des <strong>bottes</strong> si pluie.</p>" }
    assert_response :success
    assert_includes @type.reload.notes.body.to_html, "<strong>bottes</strong>"
    assert_includes lire("/api/v1/my/academy/types/#{@type.id}", "academy_type")["notes"], "bottes"
  end

  test "ajouter un type : le formulaire vide de l'écran v1 new, la première couleur libre, les formateur·rices du hub" do
    ici = @hub.contacts.create!(kind: "person", first_name: "Fanny", last_name: "Exemple", email: "fanny@exemple.org")
    ici.ranger_dans_academy!
    ailleurs = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Pau", last_name: "Exemple", email: "pau@exemple.org")
    ailleurs.ranger_dans_academy!

    n = lire("/api/v1/my/academy/types/new", "academy_type_nouveau")
    # Le hub a déjà le rouge et le vert : la première couleur libre de la palette.
    assert_equal "#F97316", n["couleur"]
    assert_equal TrainingType::COLORS.size, n["couleurs"].size
    assert_equal "", n["nom"]
    assert_empty n["tarifs"]
    assert_empty n["packs"]
    assert_empty n["formateurs"]
    assert_equal "/app/academy/types/:id/sessions", n.dig("liens", "activite"), "où la v1 mène après la création, en v2"
    assert_equal [ ici.id ], n["formateurs_proposables"].map { |c| c["id"] }, "rien d'un autre hub"
    assert_equal TrainingType::EMAIL_KINDS, n["emails"].map { |e| e["cle"] }
    assert n["emails"].all? { |e| e["actif"] }, "comme en v1, tous les emails sont actifs par défaut"

    # Toute la palette prise : la dernière couleur, comme en v1.
    (TrainingType::COLORS - [ "#EF4444", "#22C55E" ]).each_with_index { |c, i| @hub.training_types.create!(name: "T#{i}", color: c) }
    assert_equal TrainingType::COLORS.last, lire("/api/v1/my/academy/types/new", "academy_type_nouveau")["couleur"]
  end

  test "ajouter un type : l'écran crée par l'API existante, dans le hub courant" do
    assert_difference -> { @hub.training_types.count }, 1 do
      post "/api/v1/academio/types", headers: ORIGINE, as: :json, params: {
        name: "Taille douce", color: "#EF4444", default_categories: "Participation | 90 | 30 | 10", default_packs: "",
        trainer_ids: [], email_settings: { feedback: false }, experience: true
      }
    end
    assert_response :created
    cree = @hub.training_types.find(JSON.parse(response.body).dig("type", "id"))
    assert_equal "Taille douce", cree.name
    assert_equal [ 9000 ], cree.default_categories.map { |c| c[:price_cents] }
    assert cree.experience
    assert_not cree.email_enabled?("feedback")
  end

  test "sans le grant academio dans ce hub : 403 partout, rien ne sort" do
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    InterfaceGrant.find_or_create_by!(user: @moi, hub: hubs(:catalunya), interface: "academio") { |g| g.granted_by = @moi }
    [ "/api/v1/my/academy/types", "/api/v1/my/academy/types/new", "/api/v1/my/academy/types/#{@type.id}", "/api/v1/my/academy/types/#{@type.id}/workflow" ].each do |chemin|
      get chemin
      assert_response :forbidden, chemin
      assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
      assert_not_includes response.body, "Taille"
    end
    patch "/api/v1/academio/types/#{@type.id}", headers: ORIGINE, as: :json, params: { name: "Interdit" }
    assert_response :forbidden
    assert_equal "Taille", @type.reload.name
    assert_no_difference -> { TrainingType.count } do
      post "/api/v1/academio/types", headers: ORIGINE, as: :json, params: { name: "Interdit", color: "#EF4444" }
    end
    assert_response :forbidden
  end

  test "un jeton sans le scope academio : 403, même avec le grant" do
    delete session_path
    get "/api/v1/my/academy/types", headers: auth_for(@moi, %w[projecto])
    assert_response :forbidden
    get "/api/v1/my/academy/types", headers: auth_for(@moi, %w[projecto academio])
    assert_response :success
  end

  test "isolation : un type d'un autre hub n'existe pas (404), ni dans le catalogue" do
    Membership.find_or_create_by!(user: @moi, hub: hubs(:catalunya)) { |m| m.role = "admin" }
    InterfaceGrant.find_or_create_by!(user: @moi, hub: hubs(:catalunya), interface: "academio") { |g| g.granted_by = @moi }
    ailleurs = hubs(:catalunya).training_types.create!(name: "Poda catalana", color: "#3B82F6")

    lire("/api/v1/my/academy/types", "academy_types")
    assert_not_includes response.body, "Poda catalana"
    get "/api/v1/my/academy/types/#{ailleurs.id}"
    assert_response :not_found
    get "/api/v1/my/academy/types/#{ailleurs.id}/workflow"
    assert_response :not_found
    patch "/api/v1/academio/types/#{ailleurs.id}", headers: ORIGINE, as: :json, params: { name: "Volé" }
    assert_response :not_found
    assert_equal "Poda catalana", ailleurs.reload.name
  end
end
