require "test_helper"

# v2, la Messagerie en React : LES CANAUX et LA RECHERCHE dans une conversation.
# Ce que ce banc gèle, avec les règles de la v1 :
# - créer : seulement dans un projet dont je suis MEMBRE, actif, de ce hub
#   (`MessagingChannelsController`), et le canal entre dans ma colonne ;
# - renommer : membre du projet ou admin du hub (`tools#update`) ;
# - supprimer : créateur du canal ou admin du hub (`salon_supprimable?`), à la
#   corbeille, restaurable ; jamais sur un projet archivé ;
# - les canaux des projets archivés sont dans `archives`, pas dans les sections ;
# - chercher : tous les mots, accents et casse ignorés, « De : », et
#   seulement dans ce que je peux lire ;
# - rien ne traverse les hubs.
class ApiMyMessagingCanauxTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    memberships(:one_wallonie).update_column(:role, "member")
    @autre.update_columns(first_name: "Autre", last_name: "Exemple")
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def ecrire(verbe, chemin, **params) = send(verbe, chemin, params:, headers: ORIGINE, as: :json)

  def projet(nom, membre: true, hub: @hub, access: "invite_only")
    Current.set(user: @autre, hub: hub) do
      p = Project.create!(hub: hub, name: nom, kind: "circle", creator: @autre, access: access)
      p.project_memberships.create!(user: @autre)
      p.project_memberships.create!(user: @moi) if membre
      p
    end
  end

  def salon(p, createur: @autre, nom: "Chat")
    Current.set(user: createur, hub: p.hub) { p.install_tool!(kind: "campfire", name: nom, creator: createur).root_recording }
  end

  def dire(recording, texte, auteur: @autre)
    Current.set(user: auteur, hub: recording.bucket.hub) { recording.recordable.lines.create!(creator: auteur, body: texte) }
  end

  def admin! = memberships(:one_wallonie).update!(role: "admin")

  test "les projets où créer un canal : ceux dont je suis membre, actifs, de ce hub ; un canal créé entre dans ma colonne" do
    verger = projet("Verger")
    projet("Ouvert à tous", membre: false, access: "all_access")
    projet("Ancien").tap { _1.update_column(:status, "archived") }
    ailleurs = projet("Ailleurs", hub: hubs(:catalunya))

    get "/api/v1/my/messaging/channel_projects"
    assert_response :success
    assert json["offert"]
    assert_equal [ "Verger" ], json["projets"].map { _1["name"] }

    ecrire(:post, "/api/v1/my/messaging/channels", project_id: verger.id, name: "  Semis  ")
    assert_response :created
    id = json.dig("conversation", "id")
    recording = Recording.find(id)
    assert_equal verger, recording.bucket
    assert_equal "Semis", recording.title

    get "/api/v1/my/messaging"
    ids = json.dig("messagerie", "sections").flat_map { _1["canaux"] }.map { _1["id"] }
    assert_includes ids, id

    ecrire(:post, "/api/v1/my/messaging/channels", project_id: ailleurs.id, name: "Intrus")
    assert_response :unprocessable_content
    assert_equal "project_required", json.dig("error", "code")
    ecrire(:post, "/api/v1/my/messaging/channels", project_id: verger.id, name: " ")
    assert_equal "name_required", json.dig("error", "code")
    assert_equal 0, ailleurs.tools.where(kind: "campfire").count
  end

  test "renommer un canal : membre du projet ou admin du hub ; pas sur un projet archivé ; pas d'un autre hub" do
    mien = salon(projet("Verger"))
    ouvert = salon(projet("Ouvert à tous", membre: false, access: "all_access"))

    get "/api/v1/my/messaging/channels/#{mien.id}"
    assert json.dig("conversation", "renommable")
    assert_equal "Chat", json.dig("conversation", "nom_du_canal")
    ecrire(:patch, "/api/v1/my/messaging/channels/#{mien.id}/name", name: "Organisation")
    assert_response :no_content
    assert_equal "Organisation", mien.reload.title

    # Un projet ouvert où je ne suis pas membre : je lis, je ne renomme pas.
    get "/api/v1/my/messaging/channels/#{ouvert.id}"
    assert_response :success
    assert_not json.dig("conversation", "renommable")
    ecrire(:patch, "/api/v1/my/messaging/channels/#{ouvert.id}/name", name: "Pris")
    assert_response :forbidden
    assert_equal "Chat", ouvert.reload.title
    admin!
    ecrire(:patch, "/api/v1/my/messaging/channels/#{ouvert.id}/name", name: "Par l'admin")
    assert_response :no_content

    # Le modèle refuse (ici, un outil devenu invalide) : 422 nommé, rien ne change.
    mien.tool_instance.update_column(:kind, "inconnu")
    ecrire(:patch, "/api/v1/my/messaging/channels/#{mien.id}/name", name: "Refusé")
    assert_response :unprocessable_content
    assert_equal "invalid", json.dig("error", "code")
    assert_equal "Organisation", mien.reload.title
    mien.tool_instance.update_column(:kind, "campfire")

    mien.bucket.update_column(:status, "archived")
    ecrire(:patch, "/api/v1/my/messaging/channels/#{mien.id}/name", name: "Trop tard")
    assert_response :forbidden

    loin = salon(projet("Ailleurs", hub: hubs(:catalunya)))
    ecrire(:patch, "/api/v1/my/messaging/channels/#{loin.id}/name", name: "Intrus")
    assert_response :not_found
    assert_equal "Chat", loin.reload.title
  end

  test "supprimer un canal : son créateur ou un admin du hub, à la corbeille ; un membre ne le peut pas" do
    verger = projet("Verger")
    a_moi = salon(verger, createur: @moi, nom: "Le mien")
    a_lui = salon(verger, nom: "Le sien")

    get "/api/v1/my/messaging/channels/#{a_lui.id}"
    assert_not json.dig("conversation", "supprimable")
    ecrire(:delete, "/api/v1/my/messaging/channels/#{a_lui.id}")
    assert_response :forbidden
    assert a_lui.reload.status != "trashed"

    get "/api/v1/my/messaging/channels/#{a_moi.id}"
    assert json.dig("conversation", "supprimable")
    ecrire(:delete, "/api/v1/my/messaging/channels/#{a_moi.id}")
    assert_response :no_content
    assert_equal "trashed", a_moi.reload.status
    get "/api/v1/my/messaging/channels/#{a_moi.id}"
    assert_response :not_found
    get "/api/v1/my/messaging"
    assert_not_includes json.dig("messagerie", "sections").flat_map { _1["canaux"] }.map { _1["id"] }, a_moi.id

    admin!
    ecrire(:delete, "/api/v1/my/messaging/channels/#{a_lui.id}")
    assert_response :no_content

    loin = salon(projet("Ailleurs", hub: hubs(:catalunya)), createur: @moi)
    ecrire(:delete, "/api/v1/my/messaging/channels/#{loin.id}")
    assert_response :not_found
    assert_not_equal "trashed", loin.reload.status
  end

  test "un projet archivé : son canal va dans les archives de la colonne, et ne se supprime plus" do
    vieux = salon(projet("Ancien verger"), createur: @moi)
    vieux.bucket.update_column(:status, "archived")
    get "/api/v1/my/messaging"
    assert_equal [ vieux.id ], json.dig("messagerie", "archives").map { _1["id"] }
    assert_not_includes json.dig("messagerie", "sections").flat_map { _1["canaux"] }.map { _1["id"] }, vieux.id

    get "/api/v1/my/messaging/channels/#{vieux.id}"
    assert json.dig("conversation", "archive")
    assert_not json.dig("conversation", "supprimable")
    ecrire(:delete, "/api/v1/my/messaging/channels/#{vieux.id}")
    assert_response :forbidden
  end

  test "chercher dans un canal : tous les mots, sans accents, « De : » ; rien hors de ce que je peux lire" do
    verger = salon(projet("Verger"))
    dire(verger, "La récolte des pommes est prévue samedi")
    dire(verger, "Pommes et poires au marché", auteur: @moi)
    dire(verger, "Rien à voir")

    get "/api/v1/my/messaging/channels/#{verger.id}/search", params: { q: "RECOLTE pommes" }
    assert_response :success
    assert_equal [ "La récolte des pommes est prévue samedi" ], json["resultats"].map { _1["extrait"] }
    assert_equal %w[RECOLTE pommes], json["mots"]
    assert json["resultats"].first["dans_le_flux"]
    assert_equal "Autre Exemple", json["resultats"].first.dig("auteur", "name")
    assert_equal [ @moi.id, @autre.id ].sort, json["auteurs"].map { _1["id"] }.sort

    get "/api/v1/my/messaging/channels/#{verger.id}/search", params: { q: "pommes", author: @moi.id }
    assert_equal [ "Pommes et poires au marché" ], json["resultats"].map { _1["extrait"] }
    get "/api/v1/my/messaging/channels/#{verger.id}/search", params: { q: "" }
    assert_empty json["resultats"]

    # Un long message : l'extrait se centre sur le mot trouvé, « … » aux coupures.
    long = dire(verger, "#{"Avant le sujet. " * 30}Les GRÊLONS ont abîmé la serre. #{"Et après encore. " * 30}")
    get "/api/v1/my/messaging/channels/#{verger.id}/search", params: { q: "grelons" }
    extrait = json["resultats"].find { _1["id"] == long.id }["extrait"]
    assert extrait.start_with?("…") && extrait.end_with?("…")
    assert_includes extrait, "GRÊLONS"
    assert_operator extrait.index("GRÊLONS"), :>, 40, "le mot n'est pas au bord : environ un tiers de la fenêtre le précède"

    # Une réponse de fil : restée dans le fil, ou envoyée aussi dans le canal.
    racine = dire(verger, "Une question sur les haies")
    fil = Current.set(user: @autre, hub: @hub) { verger.recordable.lines.create!(creator: @autre, body: "haie de charmes dans le fil", thread_parent: racine, also_in_channel: false) }
    aussi = Current.set(user: @autre, hub: @hub) { verger.recordable.lines.create!(creator: @autre, body: "haie de charmes aussi au canal", thread_parent: racine, also_in_channel: true) }
    get "/api/v1/my/messaging/channels/#{verger.id}/search", params: { q: "charmes" }
    par_id = json["resultats"].index_by { _1["id"] }
    assert_equal [ racine.id, false ], par_id[fil.id].values_at("fil_racine_id", "dans_le_flux")
    assert_equal [ racine.id, true ], par_id[aussi.id].values_at("fil_racine_id", "dans_le_flux")

    # La portée est celle de LIRE le canal (`visible_recording!` en v1) : un
    # canal à la corbeille ou d'un autre hub ne se cherche pas.
    jete = salon(projet("Jeté"))
    dire(jete, "pommes jetées")
    jete.trash!
    get "/api/v1/my/messaging/channels/#{jete.id}/search", params: { q: "pommes" }
    assert_response :not_found
    loin = salon(projet("Ailleurs", hub: hubs(:catalunya)))
    get "/api/v1/my/messaging/channels/#{loin.id}/search", params: { q: "pommes" }
    assert_response :not_found
  end

  test "chercher dans un message direct : seulement les miens" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    Current.set(user: @autre, hub: @hub) { conv.ping_messages.create!(creator: @autre, body: "Tu as la clé de la serre ?") }
    get "/api/v1/my/messaging/pings/#{conv.id}/search", params: { q: "cle serre" }
    assert_equal 1, json["resultats"].size

    tiers = User.create!(email_address: "tiers-canaux@exemple.org", password: "motdepasse-123", first_name: "Tiers", last_name: "Exemple")
    Membership.create!(user: tiers, hub: @hub, role: "member")
    autre_conv = PingConversation.one_on_one(hub: @hub, users: [ @autre, tiers ])
    get "/api/v1/my/messaging/pings/#{autre_conv.id}/search", params: { q: "cle" }
    assert_response :not_found
  end
end
