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
  def ecrire(verb, path, **params) = send(verb, path, params:, headers: ORIGINE, as: :json)

  def projet(name, membre: true, hub: @hub, access: "invite_only")
    Current.set(user: @autre, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @autre, access: access)
      p.project_memberships.create!(user: @autre)
      p.project_memberships.create!(user: @moi) if membre
      p
    end
  end

  def salon(p, createur: @autre, nom: "Chat")
    Current.set(user: createur, hub: p.hub) { p.install_tool!(kind: "campfire", name: nom, creator: createur).root_recording }
  end

  def dire(recording, text, auteur: @autre)
    Current.set(user: auteur, hub: recording.bucket.hub) { recording.recordable.lines.create!(creator: auteur, body: text) }
  end

  def admin! = memberships(:one_wallonie).update!(role: "admin")

  test "les projets où créer un canal : ceux dont je suis membre, actifs, de ce hub ; un canal créé entre dans ma colonne" do
    orchard = projet("Verger")
    projet("Ouvert à tous", membre: false, access: "all_access")
    projet("Ancien").tap { _1.update_column(:status, "archived") }
    elsewhere = projet("Ailleurs", hub: hubs(:catalunya))

    get "/api/v1/my/messaging/channel_projects"
    assert_response :success
    assert json["offert"]
    assert_equal [ "Verger" ], json["projets"].map { _1["name"] }

    ecrire(:post, "/api/v1/my/messaging/channels", project_id: orchard.id, name: "  Semis  ")
    assert_response :created
    id = json.dig("conversation", "id")
    recording = Recording.find(id)
    assert_equal orchard, recording.bucket
    assert_equal "Semis", recording.title

    get "/api/v1/my/messaging"
    ids = json.dig("messagerie", "sections").flat_map { _1["canaux"] }.map { _1["id"] }
    assert_includes ids, id

    ecrire(:post, "/api/v1/my/messaging/channels", project_id: elsewhere.id, name: "Intrus")
    assert_response :unprocessable_content
    assert_equal "project_required", json.dig("error", "code")
    ecrire(:post, "/api/v1/my/messaging/channels", project_id: orchard.id, name: " ")
    assert_equal "name_required", json.dig("error", "code")
    assert_equal 0, elsewhere.tools.where(kind: "campfire").count
  end

  test "renommer un canal : membre du projet ou admin du hub ; pas sur un projet archivé ; pas d'un autre hub" do
    mine = salon(projet("Verger"))
    open = salon(projet("Ouvert à tous", membre: false, access: "all_access"))

    get "/api/v1/my/messaging/channels/#{mine.id}"
    assert json.dig("conversation", "renommable")
    assert_equal "Chat", json.dig("conversation", "nom_du_canal")
    ecrire(:patch, "/api/v1/my/messaging/channels/#{mine.id}/name", name: "Organisation")
    assert_response :no_content
    assert_equal "Organisation", mine.reload.title

    # Un projet ouvert où je ne suis pas membre : je lis, je ne renomme pas.
    get "/api/v1/my/messaging/channels/#{open.id}"
    assert_response :success
    assert_not json.dig("conversation", "renommable")
    ecrire(:patch, "/api/v1/my/messaging/channels/#{open.id}/name", name: "Pris")
    assert_response :forbidden
    assert_equal "Chat", open.reload.title
    admin!
    ecrire(:patch, "/api/v1/my/messaging/channels/#{open.id}/name", name: "Par l'admin")
    assert_response :no_content

    # Le modèle refuse (ici, un outil devenu invalide) : 422 nommé, rien ne change.
    mine.tool_instance.update_column(:kind, "inconnu")
    ecrire(:patch, "/api/v1/my/messaging/channels/#{mine.id}/name", name: "Refusé")
    assert_response :unprocessable_content
    assert_equal "invalid", json.dig("error", "code")
    assert_equal "Organisation", mine.reload.title
    mine.tool_instance.update_column(:kind, "campfire")

    mine.bucket.update_column(:status, "archived")
    ecrire(:patch, "/api/v1/my/messaging/channels/#{mine.id}/name", name: "Trop tard")
    assert_response :forbidden

    far = salon(projet("Ailleurs", hub: hubs(:catalunya)))
    ecrire(:patch, "/api/v1/my/messaging/channels/#{far.id}/name", name: "Intrus")
    assert_response :not_found
    assert_equal "Chat", far.reload.title
  end

  test "supprimer un canal : son créateur ou un admin du hub, à la corbeille ; un membre ne le peut pas" do
    orchard = projet("Verger")
    at_me = salon(orchard, createur: @moi, nom: "Le mien")
    theirs = salon(orchard, nom: "Le sien")

    get "/api/v1/my/messaging/channels/#{theirs.id}"
    assert_not json.dig("conversation", "supprimable")
    ecrire(:delete, "/api/v1/my/messaging/channels/#{theirs.id}")
    assert_response :forbidden
    assert theirs.reload.status != "trashed"

    get "/api/v1/my/messaging/channels/#{at_me.id}"
    assert json.dig("conversation", "supprimable")
    ecrire(:delete, "/api/v1/my/messaging/channels/#{at_me.id}")
    assert_response :no_content
    assert_equal "trashed", at_me.reload.status
    get "/api/v1/my/messaging/channels/#{at_me.id}"
    assert_response :not_found
    get "/api/v1/my/messaging"
    assert_not_includes json.dig("messagerie", "sections").flat_map { _1["canaux"] }.map { _1["id"] }, at_me.id

    admin!
    ecrire(:delete, "/api/v1/my/messaging/channels/#{theirs.id}")
    assert_response :no_content

    far = salon(projet("Ailleurs", hub: hubs(:catalunya)), createur: @moi)
    ecrire(:delete, "/api/v1/my/messaging/channels/#{far.id}")
    assert_response :not_found
    assert_not_equal "trashed", far.reload.status
  end

  test "un projet archivé : son canal va dans les archives de la colonne, et ne se supprime plus" do
    old = salon(projet("Ancien verger"), createur: @moi)
    old.bucket.update_column(:status, "archived")
    get "/api/v1/my/messaging"
    assert_equal [ old.id ], json.dig("messagerie", "archives").map { _1["id"] }
    assert_not_includes json.dig("messagerie", "sections").flat_map { _1["canaux"] }.map { _1["id"] }, old.id

    get "/api/v1/my/messaging/channels/#{old.id}"
    assert json.dig("conversation", "archive")
    assert_not json.dig("conversation", "supprimable")
    ecrire(:delete, "/api/v1/my/messaging/channels/#{old.id}")
    assert_response :forbidden
  end

  test "chercher dans un canal : tous les mots, sans accents, « De : » ; rien hors de ce que je peux lire" do
    orchard = salon(projet("Verger"))
    dire(orchard, "La récolte des pommes est prévue samedi")
    dire(orchard, "Pommes et poires au marché", auteur: @moi)
    dire(orchard, "Rien à voir")

    get "/api/v1/my/messaging/channels/#{orchard.id}/search", params: { q: "RECOLTE pommes" }
    assert_response :success
    assert_equal [ "La récolte des pommes est prévue samedi" ], json["resultats"].map { _1["extrait"] }
    assert_equal %w[RECOLTE pommes], json["mots"]
    assert json["resultats"].first["dans_le_flux"]
    assert_equal "Autre Exemple", json["resultats"].first.dig("auteur", "name")
    assert_equal [ @moi.id, @autre.id ].sort, json["auteurs"].map { _1["id"] }.sort

    get "/api/v1/my/messaging/channels/#{orchard.id}/search", params: { q: "pommes", author: @moi.id }
    assert_equal [ "Pommes et poires au marché" ], json["resultats"].map { _1["extrait"] }
    get "/api/v1/my/messaging/channels/#{orchard.id}/search", params: { q: "" }
    assert_empty json["resultats"]

    # Un long message : l'extrait se centre sur le mot trouvé, « … » aux coupures.
    long = dire(orchard, "#{"Avant le sujet. " * 30}Les GRÊLONS ont abîmé la serre. #{"Et après encore. " * 30}")
    get "/api/v1/my/messaging/channels/#{orchard.id}/search", params: { q: "grelons" }
    excerpt = json["resultats"].find { _1["id"] == long.id }["extrait"]
    assert excerpt.start_with?("…") && excerpt.end_with?("…")
    assert_includes excerpt, "GRÊLONS"
    assert_operator excerpt.index("GRÊLONS"), :>, 40, "le mot n'est pas au bord : environ un tiers de la fenêtre le précède"

    # Une réponse de fil : restée dans le fil, ou envoyée aussi dans le canal.
    root = dire(orchard, "Une question sur les haies")
    thread = Current.set(user: @autre, hub: @hub) { orchard.recordable.lines.create!(creator: @autre, body: "haie de charmes dans le fil", thread_parent: root, also_in_channel: false) }
    also = Current.set(user: @autre, hub: @hub) { orchard.recordable.lines.create!(creator: @autre, body: "haie de charmes aussi au canal", thread_parent: root, also_in_channel: true) }
    get "/api/v1/my/messaging/channels/#{orchard.id}/search", params: { q: "charmes" }
    by_id = json["resultats"].index_by { _1["id"] }
    assert_equal [ root.id, false ], by_id[thread.id].values_at("fil_racine_id", "dans_le_flux")
    assert_equal [ root.id, true ], by_id[also.id].values_at("fil_racine_id", "dans_le_flux")

    # La portée est celle de LIRE le canal (`visible_recording!` en v1) : un
    # canal à la corbeille ou d'un autre hub ne se cherche pas.
    discarded = salon(projet("Jeté"))
    dire(discarded, "pommes jetées")
    discarded.trash!
    get "/api/v1/my/messaging/channels/#{discarded.id}/search", params: { q: "pommes" }
    assert_response :not_found
    far = salon(projet("Ailleurs", hub: hubs(:catalunya)))
    get "/api/v1/my/messaging/channels/#{far.id}/search", params: { q: "pommes" }
    assert_response :not_found
  end

  test "chercher dans un message direct : seulement les miens" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    Current.set(user: @autre, hub: @hub) { conv.ping_messages.create!(creator: @autre, body: "Tu as la clé de la serre ?") }
    get "/api/v1/my/messaging/pings/#{conv.id}/search", params: { q: "cle serre" }
    assert_equal 1, json["resultats"].size

    third_party = User.create!(email_address: "tiers-canaux@exemple.org", password: "motdepasse-123", first_name: "Tiers", last_name: "Exemple")
    Membership.create!(user: third_party, hub: @hub, role: "member")
    other_conv = PingConversation.one_on_one(hub: @hub, users: [ @autre, third_party ])
    get "/api/v1/my/messaging/pings/#{other_conv.id}/search", params: { q: "cle" }
    assert_response :not_found
  end
end
