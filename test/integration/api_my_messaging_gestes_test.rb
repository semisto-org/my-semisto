require "test_helper"

# v2, la Messagerie en React : AGIR SUR UN MESSAGE. Ce que ce banc gèle :
# - le fil dit, message par message, ce que le lecteur peut en faire (modifier,
#   supprimer, masquer l'aperçu) avec les prédicats de la v1, et ce qui s'y est
#   fait (réactions et qui, citation, aperçus) ;
# - les gestes passent par les portes d'avant la v2 (`/recordings/:salon/lines`,
#   `/pings/:ping/messages`) : l'auteur corrige et supprime le sien, un autre
#   membre non, l'admin du hub supprime la ligne d'autrui dans un salon (pas
#   dans un ping) ;
# - répondre en citant : la ligne citée est cherchée dans la conversation ;
# - un salon de projet archivé : ni réaction, ni retouche, ni masquage ; on y
#   supprime encore le sien, comme en v1 ;
# - un autre hub, un ping dont on n'est pas : 404.
class ApiMyMessagingGestesTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze
  LIEN = "https://exemple.org/verger".freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    memberships(:one_wallonie).update_column(:role, "member")
    @admin = User.create!(email_address: "admin-gestes@exemple.org", password: "motdepasse-123", first_name: "Alix", last_name: "Exemple")
    Membership.create!(user: @admin, hub: @hub, role: "admin")
    @projet = Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @autre, access: "invite_only")
      p.project_memberships.create!(user: @autre)
      p.project_memberships.create!(user: @moi)
      p
    end
    @salon = Current.set(user: @autre, hub: @hub) { @projet.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording }
    connecter(@moi)
  end

  def connecter(user)
    delete session_path if Current.session
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def dire(text, auteur: @autre)
    Current.set(user: auteur, hub: @hub) { @salon.recordable.lines.create!(creator: auteur, body: text) }
  end

  def json = JSON.parse(response.body)
  def fil = (get("/api/v1/my/messaging/channels/#{@salon.id}") && json["messages"])
  def dans_le_fil(row) = fil.find { _1["id"] == row.id }
  def ligne_url(row) = "/api/v1/recordings/#{@salon.id}/lines/#{row.id}"

  test "le fil dit ce que je peux faire de chaque message, et ce qui s'y est fait" do
    own = dire("On plante samedi ?")
    mine = dire("Oui, à 9 h.", auteur: @moi)
    Current.set(user: @moi, hub: @hub) { own.boost!(booster: @moi, content: "🌱") }
    Current.set(user: @autre, hub: @hub) { mine.boost!(booster: @autre, content: "👍") }

    s = dans_le_fil(own)
    assert_equal [ [ "🌱", @moi.full_name, true ] ], s["boosts"].map { [ _1["contenu"], _1.dig("auteur", "name"), _1["mien"] ] }
    assert_not s["editable"]
    assert_not s["destroyable"]
    assert_not s["apercu_masquable"]
    m = dans_le_fil(mine)
    assert m["editable"]
    assert m["destroyable"]
    assert m["apercu_masquable"]
    assert_equal [ false ], m["boosts"].map { _1["mien"] }
    assert_nil m["reponse_a"]
  end

  test "l'auteur corrige et supprime sa ligne ; un autre membre ne touche pas à celle d'autrui" do
    own = dire("On plante samedi ?")
    mine = dire("Brouillon", auteur: @moi)

    patch ligne_url(mine), params: { body: "Corrigé" }, headers: ORIGINE, as: :json
    assert_response :success
    assert_equal "Corrigé", dans_le_fil(mine)["corps"]

    patch ligne_url(own), params: { body: "Piraté" }, headers: ORIGINE, as: :json
    assert_response :forbidden
    delete ligne_url(own), headers: ORIGINE, as: :json
    assert_response :forbidden
    assert_equal "On plante samedi ?", own.reload.body

    delete ligne_url(mine), headers: ORIGINE, as: :json
    assert_response :no_content
    assert_not CampfireLine.exists?(mine.id)
  end

  test "l'admin du hub supprime la ligne d'autrui, sans pouvoir la réécrire" do
    Current.set(user: @autre, hub: @hub) { @projet.project_memberships.create!(user: @admin) }
    own = dire("Donnée sensible")
    connecter(@admin)

    s = dans_le_fil(own)
    assert s["destroyable"]
    assert_not s["editable"]

    patch ligne_url(own), params: { body: "Réécrit" }, headers: ORIGINE, as: :json
    assert_response :forbidden
    delete ligne_url(own), headers: ORIGINE, as: :json
    assert_response :no_content
    assert_not CampfireLine.exists?(own.id)
  end

  test "réagir : ajouter puis retirer la sienne ; celle d'un autre ne se retire pas" do
    own = dire("On plante samedi ?")
    post "#{ligne_url(own)}/boost", params: { content: "🚀" }, headers: ORIGINE, as: :json
    assert_response :created
    boost = dans_le_fil(own)["boosts"].sole
    assert_equal [ "🚀", true ], [ boost["contenu"], boost["mien"] ]

    connecter(@autre)
    delete "#{ligne_url(own)}/boost", params: { boost_id: boost["id"] }, headers: ORIGINE, as: :json
    assert_response :forbidden

    connecter(@moi)
    delete "#{ligne_url(own)}/boost", params: { boost_id: boost["id"] }, headers: ORIGINE, as: :json
    assert_response :success
    assert_empty dans_le_fil(own)["boosts"]
  end

  test "répondre en citant : la citation vient de ce salon, pas d'ailleurs" do
    own = dire("On plante samedi ?")
    elsewhere = Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Compta", kind: "circle", creator: @autre, access: "invite_only")
      p.project_memberships.create!(user: @autre)
      p.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording.recordable.lines.create!(creator: @autre, body: "Secret")
    end

    post "/api/v1/my/messaging/channels/#{@salon.id}/messages", params: { body: "Oui !", reply_to_id: own.id }, headers: ORIGINE, as: :json
    assert_response :created
    assert_equal({ "id" => own.id, "auteur" => @autre.display_name, "extrait" => "On plante samedi ?" }, json.dig("message", "reponse_a"))

    post "/api/v1/my/messaging/channels/#{@salon.id}/messages", params: { body: "Et ça ?", reply_to_id: elsewhere.id }, headers: ORIGINE, as: :json
    assert_response :created
    assert_nil json.dig("message", "reponse_a")
    assert_nil CampfireLine.find(json.dig("message", "id")).reply_to_id
  end

  test "masquer l'aperçu de son lien : la carte part pour tout le monde, le lien reste" do
    preview = LinkPreview.create!(url: LIEN, url_digest: LinkPreview.digest(LIEN), status: "ready", title: "Le verger", site_name: "Exemple")
    mine = dire("Regarde #{LIEN}", auteur: @moi)
    mine.update_columns(link_preview_id: preview.id)
    own = dire("Et #{LIEN}")
    own.update_columns(link_preview_id: preview.id)

    assert_equal [ [ LIEN, "Le verger", "Exemple" ] ], dans_le_fil(mine)["apercus"].map { _1.values_at("url", "titre", "site") }

    delete "#{ligne_url(own)}/preview", headers: ORIGINE, as: :json
    assert_response :forbidden
    delete "#{ligne_url(mine)}/preview", headers: ORIGINE, as: :json
    assert_response :no_content
    assert mine.reload.link_preview_masque?
    assert_empty dans_le_fil(mine)["apercus"]
    assert_includes dans_le_fil(mine)["corps"], LIEN
  end

  test "un message écrit en texte riche dans la v1 se modifie, et l'éditeur reçoit son HTML" do
    rich = Current.set(user: @moi, hub: @hub) { @salon.recordable.lines.create!(creator: @moi, rich_body: "<p><strong>Gras</strong></p>") }
    m = dans_le_fil(rich)
    assert m["editable"]
    assert m["destroyable"]
    assert_includes m["corps_edition"], "<strong>Gras</strong>"
  end

  test "salon d'un projet archivé : ni réaction, ni retouche, ni masquage ; supprimer le sien reste permis" do
    own = dire("On plante samedi ?")
    mine = dire("Oui #{LIEN}", auteur: @moi)
    Current.set(user: @moi, hub: @hub) { own.boost!(booster: @moi, content: "🌱") }
    boost = own.boosts.sole
    @projet.update_columns(status: "archived")

    m = dans_le_fil(mine)
    assert_not m["editable"]
    assert_not m["apercu_masquable"]
    assert m["destroyable"]

    assert_no_difference -> { Boost.count } do
      post "#{ligne_url(own)}/boost", params: { content: "🚀" }, headers: ORIGINE, as: :json
    end
    assert_response :forbidden
    assert_equal "read_only_project", json.dig("error", "code")
    delete "#{ligne_url(own)}/boost", params: { boost_id: boost.id }, headers: ORIGINE, as: :json
    assert_equal "read_only_project", json.dig("error", "code")
    patch ligne_url(mine), params: { body: "Corrigé" }, headers: ORIGINE, as: :json
    assert_equal "read_only_project", json.dig("error", "code")
    delete "#{ligne_url(mine)}/preview", headers: ORIGINE, as: :json
    assert_equal "read_only_project", json.dig("error", "code")
    assert_not mine.reload.link_preview_masque?

    delete ligne_url(mine), headers: ORIGINE, as: :json
    assert_response :no_content
    assert_not CampfireLine.exists?(mine.id)
  end

  test "un salon d'un autre hub, ou sans la même origine : rien ne passe" do
    mine = dire("Brouillon", auteur: @moi)
    elsewhere = hubs(:catalunya)
    Membership.find_or_create_by!(user: @moi, hub: elsewhere) { |m| m.role = "member" }
    other_hub = { "X-Hub-Id" => elsewhere.id.to_s, **ORIGINE }

    patch ligne_url(mine), params: { body: "Ailleurs" }, headers: other_hub, as: :json
    assert_response :not_found
    post "#{ligne_url(mine)}/boost", params: { content: "🚀" }, headers: other_hub, as: :json
    assert_response :not_found
    delete ligne_url(mine), headers: other_hub, as: :json
    assert_response :not_found

    delete ligne_url(mine), as: :json
    assert_response :forbidden
    assert_equal "cross_origin", json.dig("error", "code")
    assert CampfireLine.exists?(mine.id)
  end

  test "message direct : corriger, réagir, citer, masquer, supprimer le sien ; l'admin n'y supprime rien d'autrui" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    own = conv.ping_messages.create!(creator: @autre, body: "Tu as la clé ?")
    url = ->(m) { "/api/v1/pings/#{conv.id}/messages/#{m.id}" }

    post "/api/v1/my/messaging/pings/#{conv.id}/messages", params: { body: "Oui #{LIEN}", reply_to_id: own.id }, headers: ORIGINE, as: :json
    assert_response :created
    mine = PingMessage.find(json.dig("message", "id"))
    assert_equal own.id, json.dig("message", "reponse_a", "id")
    assert json.dig("message", "editable")
    assert json.dig("message", "destroyable")

    get "/api/v1/my/messaging/pings/#{conv.id}"
    s = json["messages"].find { _1["id"] == own.id }
    assert_not s["editable"]
    assert_not s["destroyable"]

    patch url.(mine), params: { body: "Oui, dans la boîte" }, headers: ORIGINE, as: :json
    assert_response :success
    patch url.(own), params: { body: "Piraté" }, headers: ORIGINE, as: :json
    assert_response :forbidden
    post "#{url.(own)}/boost", params: { content: "👍" }, headers: ORIGINE, as: :json
    assert_response :created
    delete "#{url.(own)}/preview", headers: ORIGINE, as: :json
    assert_response :forbidden
    delete "#{url.(mine)}/preview", headers: ORIGINE, as: :json
    assert_response :no_content
    assert mine.reload.link_preview_masque?

    get "/api/v1/my/messaging/pings/#{conv.id}"
    assert_equal [ "👍" ], json["messages"].find { _1["id"] == own.id }["boosts"].map { _1["contenu"] }
    assert_equal "Oui, dans la boîte", json["messages"].find { _1["id"] == mine.id }["corps"]

    delete url.(mine), headers: ORIGINE, as: :json
    assert_response :no_content
    assert_not PingMessage.exists?(mine.id)

    group = PingConversation.create!(hub: @hub, name: "Groupe")
    [ @moi, @admin, @autre ].each { |u| group.ping_participants.create!(user: u) }
    at_me = group.ping_messages.create!(creator: @moi, body: "Coucou")
    connecter(@admin)
    get "/api/v1/my/messaging/pings/#{group.id}"
    assert_not json["messages"].find { _1["id"] == at_me.id }["destroyable"]
    delete "/api/v1/pings/#{group.id}/messages/#{at_me.id}", headers: ORIGINE, as: :json
    assert_response :forbidden
  end

  test "une citation ne fait jamais lire un ping d'une autre conversation" do
    third_party = User.create!(email_address: "tiers-citation@exemple.org", password: "motdepasse-123", first_name: "Tiers", last_name: "Exemple")
    Membership.create!(user: third_party, hub: @hub, role: "member")
    private = PingConversation.one_on_one(hub: @hub, users: [ @autre, third_party ])
    secret = private.ping_messages.create!(creator: @autre, body: "Code du portail : secret")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])

    # L'API ne stocke pas un id d'ailleurs.
    post "/api/v1/my/messaging/pings/#{conv.id}/messages", params: { body: "Et ça ?", reply_to_id: secret.id }, headers: ORIGINE, as: :json
    assert_nil conv.ping_messages.order(:id).last.reply_to_id

    # Le modèle refuse une citation d'une autre conversation.
    outside = conv.ping_messages.new(creator: @moi, body: "Intrus", reply_to: secret)
    assert_not outside.valid?
    assert outside.errors.of_kind?(:reply_to, :invalid)

    # Une citation stockée avant la borne ne s'affiche pas dans le fil.
    former = conv.ping_messages.create!(creator: @moi, body: "Avant la borne")
    former.update_columns(reply_to_id: secret.id)
    get "/api/v1/my/messaging/pings/#{conv.id}"
    assert_response :success
    assert_nil json["messages"].find { _1["id"] == former.id }["reponse_a"]
    assert_not_includes response.body, "secret"
  end

  test "une ligne de salon ne cite pas une ligne d'un autre salon, même stockée" do
    elsewhere = Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Compta", kind: "circle", creator: @autre, access: "invite_only")
      p.project_memberships.create!(user: @autre)
      p.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording.recordable.lines.create!(creator: @autre, body: "Ligne secrète")
    end
    outside = Current.set(user: @moi, hub: @hub) { @salon.recordable.lines.new(creator: @moi, body: "Intrus", reply_to: elsewhere) }
    assert_not outside.valid?

    mine = dire("Avant la borne", auteur: @moi)
    mine.update_columns(reply_to_id: elsewhere.id)
    assert_nil dans_le_fil(mine)["reponse_a"]
    assert_not_includes response.body, "secrète"
  end

  test "la citation nomme l'auteur par son prénom, comme la v1" do
    own = dire("On plante samedi ?")
    post "/api/v1/my/messaging/channels/#{@salon.id}/messages", params: { body: "Oui", reply_to_id: own.id }, headers: ORIGINE, as: :json
    assert_equal @autre.display_name, json.dig("message", "reponse_a", "auteur")
  end

  test "un ping dont je ne suis pas : 404 pour chaque geste" do
    third_party = User.create!(email_address: "tiers-gestes@exemple.org", password: "motdepasse-123", first_name: "Tiers", last_name: "Exemple")
    Membership.create!(user: third_party, hub: @hub, role: "member")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @autre, third_party ])
    own = conv.ping_messages.create!(creator: @autre, body: "Privé")
    url = "/api/v1/pings/#{conv.id}/messages/#{own.id}"

    patch url, params: { body: "Intrus" }, headers: ORIGINE, as: :json
    assert_response :not_found
    delete url, headers: ORIGINE, as: :json
    assert_response :not_found
    post "#{url}/boost", params: { content: "👀" }, headers: ORIGINE, as: :json
    assert_response :not_found
    delete "#{url}/preview", headers: ORIGINE, as: :json
    assert_response :not_found
    post "/api/v1/my/messaging/pings/#{conv.id}/messages", params: { body: "Intrus", reply_to_id: own.id }, headers: ORIGINE, as: :json
    assert_response :not_found
    assert_equal "Privé", own.reload.body
    assert_empty own.boosts
  end
end
