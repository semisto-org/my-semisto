require "test_helper"

# v2, le Playbook du hub (GET /api/v1/my/playbook, /chapters/:id, /pages/:id,
# /pages/:id/history, POST /pages/:id/read). Ce que ce banc gèle, d'après la v1
# (`PlaybookTest`) :
# - l'équipe lit les pages publiées, jamais les brouillons (404) ; l'admin et le
#   co-auteur les voient, avec leur statut ;
# - les gestes d'écriture : nouveau chapitre et corbeille pour l'admin,
#   nouvelle page pour le co-auteur, « Modifier » pour qui peut écrire ;
# - la page : corps, auteurs, page précédente et suivante, fil, visite notée ;
# - « J'ai lu » sur une page clé : elle quitte « à lire » ; qui l'a lue, pour
#   l'admin seulement ; refusé en prise d'identité ;
# - l'historique : qui a modifié quoi ;
# - l'isolation : rien d'un autre hub ; sans QG, pas de Playbook ; sans
#   session : 401 ; un jeton sans projecto : 403.
# Personnes fictives.
class ApiMyPlaybookTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @admin = users(:one)  # admin de Wallonie
    @membre = users(:two) # membre de Wallonie
    @hub = hubs(:wallonie)
    @hub.ensure_hq!(@admin)
    @chapitre = PlaybookChapter.compose!(hub: @hub, creator: @admin, title: "Notre gouvernance")
    @publiee = PlaybookPage.compose!(@chapitre, creator: @admin, title: "Prise de décision",
                                                body: "<p>Nous décidons par consentement.</p>", status: "published")
    @cle = PlaybookPage.compose!(@chapitre, creator: @admin, title: "Nos valeurs",
                                            body: "<p>Le vivant d'abord.</p>", status: "published", key_page: true)
    @brouillon = PlaybookPage.compose!(@chapitre, creator: @admin, title: "Rôles en chantier", body: "<p>À écrire</p>")
  end

  def json = JSON.parse(response.body)

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def lire(chemin)
    get "/api/v1/my/playbook#{chemin}"
    assert_response :success
    json
  end

  test "l'équipe lit l'accueil : chapitres, pages publiées, pages clés à lire ; ni brouillon ni lien d'écriture" do
    connecter @membre
    d = lire("")["playbook"]
    chapitre = d["sommaire"]["chapitres"].sole
    assert_equal "Notre gouvernance", chapitre["titre"]
    assert_equal "/app/playbook/chapitres/#{@chapitre.id}", chapitre["lien"]
    assert_equal [ "Prise de décision", "Nos valeurs" ], chapitre["pages"].map { _1["titre"] }
    assert_equal [ "Nos valeurs" ], d["a_lire"].map { _1["titre"] }
    assert_equal "Une page clé à lire", d["a_lire_titre"]
    assert_equal false, d["gestion"]
    assert_equal false, d["sommaire"]["gestion"]

    c = lire("/chapters/#{@chapitre.id}")["playbook_chapter"]
    assert_equal [ "Prise de décision", "Nos valeurs" ], c["pages"].map { _1["titre"] }
    assert RecordingVisit.exists?(user: @membre, recording: @chapitre), "ouvrir un chapitre compte une visite, comme la v1"
    assert_equal({ "ecrire" => false, "modifier" => false }, c["gestes"])

    get "/api/v1/my/playbook/pages/#{@brouillon.id}"
    assert_response :not_found
    get "/api/v1/my/playbook/pages/#{@brouillon.id}/history"
    assert_response :not_found
  end

  test "l'admin voit les brouillons avec leur statut, et ses gestes d'écriture" do
    connecter @admin
    d = lire("")["playbook"]
    pages = d["sommaire"]["chapitres"].sole["pages"]
    assert_equal({ "cle" => "draft", "libelle" => "Brouillon" }, pages.find { _1["titre"] == "Rôles en chantier" }["statut"])
    assert d["gestion"]

    c = lire("/chapters/#{@chapitre.id}")["playbook_chapter"]
    assert_equal({ "ecrire" => true, "modifier" => true }, c["gestes"])

    p = lire("/pages/#{@brouillon.id}")["playbook_page"]
    assert_equal "Brouillon", p["statut"]["libelle"]
    assert p["gestes"]["modifier"]
  end

  test "un co-auteur du chapitre écrit des pages mais ne gère pas le chapitre" do
    @chapitre.recordable.coauthorships.create!(user: @membre, granted_by: @admin)
    connecter @membre
    c = lire("/chapters/#{@chapitre.id}")["playbook_chapter"]
    assert_equal({ "ecrire" => true, "modifier" => false }, c["gestes"])
    assert_equal [ @membre.display_name ], c["coauteurs"].map { _1["nom"] }
    assert lire("/pages/#{@brouillon.id}")["playbook_page"]["gestes"]["modifier"]
  end

  test "la page : corps, auteurs, voisines, fil ; ouvrir la page compte une visite" do
    connecter @membre
    p = lire("/pages/#{@publiee.id}")["playbook_page"]
    assert_equal "Prise de décision", p["titre"]
    assert_includes p["corps_html"], "Nous décidons par consentement."
    assert_equal [ @admin.display_name ], p["auteurs"].map { _1["nom"] }
    assert_equal({ "id" => @chapitre.id, "titre" => "Notre gouvernance", "lien" => "/app/playbook/chapitres/#{@chapitre.id}" }, p["chapitre"])
    assert_nil p["precedente"]
    assert_equal "Nos valeurs", p["suivante"]["titre"]
    assert_nil p["page_cle"]
    assert_nil p["revision"]
    assert_equal false, p["gestes"]["modifier"]
    assert p["fil_ouvert"]
    assert_equal @hub.id, p["hub_id"]
    assert p.key?("fil")
    assert RecordingVisit.exists?(user: @membre, recording: @publiee)

    # Le fil passe par la spine, comme sur les autres pages v2 : tout lecteur commente et suit.
    post "/api/v1/recordings/#{@publiee.id}/comments", params: { body: "<p>Et le vote sans objection ?</p>" }, headers: ORIGINE, as: :json
    assert_response :created
    post "/api/v1/recordings/#{@publiee.id}/subscription", headers: ORIGINE
    assert_response :success
    fil = lire("/pages/#{@publiee.id}")["playbook_page"]["fil"]
    assert_match "Et le vote sans objection ?", fil["commentaires"].sole["body_html"]
    assert fil["abonne"]

    v = lire("/pages/#{@cle.id}")["playbook_page"]
    assert_equal "Prise de décision", v["precedente"]["titre"]
    assert_nil v["suivante"], "le brouillon n'est pas une voisine pour qui ne peut pas l'écrire"
    assert_nil v["page_cle"]["lue"]
    assert_nil v["page_cle"]["lecteurs"]
  end

  test "« J'ai lu » sur une page clé : elle quitte « à lire » ; l'admin voit qui l'a lue" do
    connecter @membre
    post "/api/v1/my/playbook/pages/#{@cle.id}/read", headers: ORIGINE
    assert_response :success
    assert_equal "Merci, c'est noté.", json["notice"]
    assert_match "Tu as lu cette page le", json["playbook_page"]["page_cle"]["lue"]
    assert_equal [], lire("")["playbook"]["a_lire"]

    post "/api/v1/my/playbook/pages/#{@publiee.id}/read", headers: ORIGINE
    assert_response :unprocessable_content
    assert_equal "not_a_key_page", json.dig("error", "code")

    connecter @admin
    lecteurs = lire("/pages/#{@cle.id}")["playbook_page"]["page_cle"]["lecteurs"]
    assert_equal "Lue par une personne", lecteurs["titre"]
    assert_equal @membre.display_name, lecteurs["noms"]
  end

  test "écrire exige la même origine ; en prise d'identité, « J'ai lu » est refusé" do
    connecter @membre
    post "/api/v1/my/playbook/pages/#{@cle.id}/read"
    assert_response :forbidden
    assert_not @cle.recordable.reads.exists?(user: @membre)

    @admin.update!(superadmin: true)
    connecter @admin
    post network_impersonations_path, params: { user_id: @membre.id, hub_id: @hub.id }
    assert_equal @membre, ImpersonationSession.order(:id).last.target_user
    lire("/pages/#{@cle.id}")
    post "/api/v1/my/playbook/pages/#{@cle.id}/read", headers: ORIGINE
    assert_response :forbidden
    assert_equal "impersonation_refused", json.dig("error", "code")
    assert_not @cle.recordable.reads.exists?(user: @membre)
  end

  test "l'historique : qui a modifié quoi" do
    @publiee.recordable.revise!(author: @admin, title: "Décider ensemble", body: "<p>Nous décidons par consentement, ensemble.</p>")
    connecter @membre
    p = lire("/pages/#{@publiee.id}")["playbook_page"]
    assert_equal "une version précédente", p["historique"]["libelle"]
    assert_equal "/app/playbook/pages/#{@publiee.id}/historique", p["historique"]["lien"]

    h = lire("/pages/#{@publiee.id}/history")["playbook_history"]
    version = h["versions"].sole
    assert_equal({ "avant" => "Prise de décision", "apres" => "Décider ensemble" }, version["titre"])
    assert_match @admin.display_name, version["libelle"]
    assert(version["morceaux"].any? { _1["genre"] == "ajoute" })
  end

  test "isolation : rien d'un autre hub ; sans QG, pas de Playbook ; sans session : 401 ; sans projecto : 403" do
    autre = hubs(:catalunya)
    sign_in_as @admin
    post switch_hub_path(autre)
    get "/api/v1/my/playbook"
    assert_response :not_found, "un hub sans QG n'a pas de Playbook"

    autre.ensure_hq!(@admin)
    ailleurs = PlaybookChapter.compose!(hub: autre, creator: @admin, title: "Ailleurs")
    page_ailleurs = PlaybookPage.compose!(ailleurs, creator: @admin, title: "Page d'ailleurs", body: "<p>x</p>", status: "published")

    connecter @admin
    get "/api/v1/my/playbook/chapters/#{ailleurs.id}"
    assert_response :not_found
    get "/api/v1/my/playbook/pages/#{page_ailleurs.id}"
    assert_response :not_found
    post "/api/v1/my/playbook/pages/#{page_ailleurs.id}/read", headers: ORIGINE
    assert_response :not_found

    reset!
    get "/api/v1/my/playbook"
    assert_response :unauthorized

    jeton = ApiToken.create!(user: @membre, name: "planto-#{SecureRandom.hex(3)}", scopes: %w[planto])
    get "/api/v1/my/playbook", headers: { "Authorization" => "Bearer #{jeton.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", json.dig("error", "code")
  end

  # Comme la v1 : commenter et suivre écrivent dans le QG. Un QG `invite_only`
  # dont on n'est pas membre se lit sans le composeur (la spine refuse 403
  # `read_only_project`, l'écran v1 aussi).
  test "un QG invite_only dont on n'est pas membre : on lit la page, le fil se lit sans composeur" do
    @hub.hq_project.update_columns(access: "invite_only")
    connecter @membre
    p = lire("/pages/#{@publiee.id}")["playbook_page"]
    assert_equal false, p["fil_ouvert"]
    post "/api/v1/recordings/#{@publiee.id}/comments", params: { body: "<p>Et si ?</p>" }, headers: ORIGINE, as: :json
    assert_response :forbidden
    assert_equal "read_only_project", json.dig("error", "code")
    post "/playbook/pages/#{@publiee.id}/comments", params: { comment: { body: "<p>Et si ?</p>" } }
    assert_response :forbidden
    assert_equal 0, @publiee.comments.count

    @hub.hq_project.project_memberships.create!(user: @membre)
    assert lire("/pages/#{@publiee.id}")["playbook_page"]["fil_ouvert"]
  end
end
