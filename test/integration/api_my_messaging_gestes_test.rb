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

  def dire(texte, auteur: @autre)
    Current.set(user: auteur, hub: @hub) { @salon.recordable.lines.create!(creator: auteur, body: texte) }
  end

  def json = JSON.parse(response.body)
  def fil = (get("/api/v1/my/messaging/channels/#{@salon.id}") && json["messages"])
  def dans_le_fil(ligne) = fil.find { _1["id"] == ligne.id }
  def ligne_url(ligne) = "/api/v1/recordings/#{@salon.id}/lines/#{ligne.id}"

  test "le fil dit ce que je peux faire de chaque message, et ce qui s'y est fait" do
    sienne = dire("On plante samedi ?")
    mienne = dire("Oui, à 9 h.", auteur: @moi)
    Current.set(user: @moi, hub: @hub) { sienne.boost!(booster: @moi, content: "🌱") }
    Current.set(user: @autre, hub: @hub) { mienne.boost!(booster: @autre, content: "👍") }

    s = dans_le_fil(sienne)
    assert_equal [ [ "🌱", @moi.full_name, true ] ], s["boosts"].map { [ _1["contenu"], _1.dig("auteur", "name"), _1["mien"] ] }
    assert_not s["editable"]
    assert_not s["destroyable"]
    assert_not s["apercu_masquable"]
    m = dans_le_fil(mienne)
    assert m["editable"]
    assert m["destroyable"]
    assert m["apercu_masquable"]
    assert_equal [ false ], m["boosts"].map { _1["mien"] }
    assert_nil m["reponse_a"]
  end

  test "l'auteur corrige et supprime sa ligne ; un autre membre ne touche pas à celle d'autrui" do
    sienne = dire("On plante samedi ?")
    mienne = dire("Brouillon", auteur: @moi)

    patch ligne_url(mienne), params: { body: "Corrigé" }, headers: ORIGINE, as: :json
    assert_response :success
    assert_equal "Corrigé", dans_le_fil(mienne)["corps"]

    patch ligne_url(sienne), params: { body: "Piraté" }, headers: ORIGINE, as: :json
    assert_response :forbidden
    delete ligne_url(sienne), headers: ORIGINE, as: :json
    assert_response :forbidden
    assert_equal "On plante samedi ?", sienne.reload.body

    delete ligne_url(mienne), headers: ORIGINE, as: :json
    assert_response :no_content
    assert_not CampfireLine.exists?(mienne.id)
  end

  test "l'admin du hub supprime la ligne d'autrui, sans pouvoir la réécrire" do
    Current.set(user: @autre, hub: @hub) { @projet.project_memberships.create!(user: @admin) }
    sienne = dire("Donnée sensible")
    connecter(@admin)

    s = dans_le_fil(sienne)
    assert s["destroyable"]
    assert_not s["editable"]

    patch ligne_url(sienne), params: { body: "Réécrit" }, headers: ORIGINE, as: :json
    assert_response :forbidden
    delete ligne_url(sienne), headers: ORIGINE, as: :json
    assert_response :no_content
    assert_not CampfireLine.exists?(sienne.id)
  end

  test "réagir : ajouter puis retirer la sienne ; celle d'un autre ne se retire pas" do
    sienne = dire("On plante samedi ?")
    post "#{ligne_url(sienne)}/boost", params: { content: "🚀" }, headers: ORIGINE, as: :json
    assert_response :created
    boost = dans_le_fil(sienne)["boosts"].sole
    assert_equal [ "🚀", true ], [ boost["contenu"], boost["mien"] ]

    connecter(@autre)
    delete "#{ligne_url(sienne)}/boost", params: { boost_id: boost["id"] }, headers: ORIGINE, as: :json
    assert_response :forbidden

    connecter(@moi)
    delete "#{ligne_url(sienne)}/boost", params: { boost_id: boost["id"] }, headers: ORIGINE, as: :json
    assert_response :success
    assert_empty dans_le_fil(sienne)["boosts"]
  end

  test "répondre en citant : la citation vient de ce salon, pas d'ailleurs" do
    sienne = dire("On plante samedi ?")
    ailleurs = Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Compta", kind: "circle", creator: @autre, access: "invite_only")
      p.project_memberships.create!(user: @autre)
      p.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording.recordable.lines.create!(creator: @autre, body: "Secret")
    end

    post "/api/v1/my/messaging/channels/#{@salon.id}/messages", params: { body: "Oui !", reply_to_id: sienne.id }, headers: ORIGINE, as: :json
    assert_response :created
    assert_equal({ "id" => sienne.id, "auteur" => @autre.display_name, "extrait" => "On plante samedi ?" }, json.dig("message", "reponse_a"))

    post "/api/v1/my/messaging/channels/#{@salon.id}/messages", params: { body: "Et ça ?", reply_to_id: ailleurs.id }, headers: ORIGINE, as: :json
    assert_response :created
    assert_nil json.dig("message", "reponse_a")
    assert_nil CampfireLine.find(json.dig("message", "id")).reply_to_id
  end

  test "masquer l'aperçu de son lien : la carte part pour tout le monde, le lien reste" do
    apercu = LinkPreview.create!(url: LIEN, url_digest: LinkPreview.digest(LIEN), status: "ready", title: "Le verger", site_name: "Exemple")
    mienne = dire("Regarde #{LIEN}", auteur: @moi)
    mienne.update_columns(link_preview_id: apercu.id)
    sienne = dire("Et #{LIEN}")
    sienne.update_columns(link_preview_id: apercu.id)

    assert_equal [ [ LIEN, "Le verger", "Exemple" ] ], dans_le_fil(mienne)["apercus"].map { _1.values_at("url", "titre", "site") }

    delete "#{ligne_url(sienne)}/preview", headers: ORIGINE, as: :json
    assert_response :forbidden
    delete "#{ligne_url(mienne)}/preview", headers: ORIGINE, as: :json
    assert_response :no_content
    assert mienne.reload.link_preview_masque?
    assert_empty dans_le_fil(mienne)["apercus"]
    assert_includes dans_le_fil(mienne)["corps"], LIEN
  end

  test "un message écrit en texte riche dans la v1 se modifie, et l'éditeur reçoit son HTML" do
    riche = Current.set(user: @moi, hub: @hub) { @salon.recordable.lines.create!(creator: @moi, rich_body: "<p><strong>Gras</strong></p>") }
    m = dans_le_fil(riche)
    assert m["editable"]
    assert m["destroyable"]
    assert_includes m["corps_edition"], "<strong>Gras</strong>"
  end

  test "salon d'un projet archivé : ni réaction, ni retouche, ni masquage ; supprimer le sien reste permis" do
    sienne = dire("On plante samedi ?")
    mienne = dire("Oui #{LIEN}", auteur: @moi)
    Current.set(user: @moi, hub: @hub) { sienne.boost!(booster: @moi, content: "🌱") }
    boost = sienne.boosts.sole
    @projet.update_columns(status: "archived")

    m = dans_le_fil(mienne)
    assert_not m["editable"]
    assert_not m["apercu_masquable"]
    assert m["destroyable"]

    assert_no_difference -> { Boost.count } do
      post "#{ligne_url(sienne)}/boost", params: { content: "🚀" }, headers: ORIGINE, as: :json
    end
    assert_response :forbidden
    assert_equal "read_only_project", json.dig("error", "code")
    delete "#{ligne_url(sienne)}/boost", params: { boost_id: boost.id }, headers: ORIGINE, as: :json
    assert_equal "read_only_project", json.dig("error", "code")
    patch ligne_url(mienne), params: { body: "Corrigé" }, headers: ORIGINE, as: :json
    assert_equal "read_only_project", json.dig("error", "code")
    delete "#{ligne_url(mienne)}/preview", headers: ORIGINE, as: :json
    assert_equal "read_only_project", json.dig("error", "code")
    assert_not mienne.reload.link_preview_masque?

    delete ligne_url(mienne), headers: ORIGINE, as: :json
    assert_response :no_content
    assert_not CampfireLine.exists?(mienne.id)
  end

  test "un salon d'un autre hub, ou sans la même origine : rien ne passe" do
    mienne = dire("Brouillon", auteur: @moi)
    ailleurs = hubs(:catalunya)
    Membership.find_or_create_by!(user: @moi, hub: ailleurs) { |m| m.role = "member" }
    autre_hub = { "X-Hub-Id" => ailleurs.id.to_s, **ORIGINE }

    patch ligne_url(mienne), params: { body: "Ailleurs" }, headers: autre_hub, as: :json
    assert_response :not_found
    post "#{ligne_url(mienne)}/boost", params: { content: "🚀" }, headers: autre_hub, as: :json
    assert_response :not_found
    delete ligne_url(mienne), headers: autre_hub, as: :json
    assert_response :not_found

    delete ligne_url(mienne), as: :json
    assert_response :forbidden
    assert_equal "cross_origin", json.dig("error", "code")
    assert CampfireLine.exists?(mienne.id)
  end

  test "message direct : corriger, réagir, citer, masquer, supprimer le sien ; l'admin n'y supprime rien d'autrui" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    sien = conv.ping_messages.create!(creator: @autre, body: "Tu as la clé ?")
    url = ->(m) { "/api/v1/pings/#{conv.id}/messages/#{m.id}" }

    post "/api/v1/my/messaging/pings/#{conv.id}/messages", params: { body: "Oui #{LIEN}", reply_to_id: sien.id }, headers: ORIGINE, as: :json
    assert_response :created
    mien = PingMessage.find(json.dig("message", "id"))
    assert_equal sien.id, json.dig("message", "reponse_a", "id")
    assert json.dig("message", "editable")
    assert json.dig("message", "destroyable")

    get "/api/v1/my/messaging/pings/#{conv.id}"
    s = json["messages"].find { _1["id"] == sien.id }
    assert_not s["editable"]
    assert_not s["destroyable"]

    patch url.(mien), params: { body: "Oui, dans la boîte" }, headers: ORIGINE, as: :json
    assert_response :success
    patch url.(sien), params: { body: "Piraté" }, headers: ORIGINE, as: :json
    assert_response :forbidden
    post "#{url.(sien)}/boost", params: { content: "👍" }, headers: ORIGINE, as: :json
    assert_response :created
    delete "#{url.(sien)}/preview", headers: ORIGINE, as: :json
    assert_response :forbidden
    delete "#{url.(mien)}/preview", headers: ORIGINE, as: :json
    assert_response :no_content
    assert mien.reload.link_preview_masque?

    get "/api/v1/my/messaging/pings/#{conv.id}"
    assert_equal [ "👍" ], json["messages"].find { _1["id"] == sien.id }["boosts"].map { _1["contenu"] }
    assert_equal "Oui, dans la boîte", json["messages"].find { _1["id"] == mien.id }["corps"]

    delete url.(mien), headers: ORIGINE, as: :json
    assert_response :no_content
    assert_not PingMessage.exists?(mien.id)

    groupe = PingConversation.create!(hub: @hub, name: "Groupe")
    [ @moi, @admin, @autre ].each { |u| groupe.ping_participants.create!(user: u) }
    a_moi = groupe.ping_messages.create!(creator: @moi, body: "Coucou")
    connecter(@admin)
    get "/api/v1/my/messaging/pings/#{groupe.id}"
    assert_not json["messages"].find { _1["id"] == a_moi.id }["destroyable"]
    delete "/api/v1/pings/#{groupe.id}/messages/#{a_moi.id}", headers: ORIGINE, as: :json
    assert_response :forbidden
  end

  test "une citation ne fait jamais lire un ping d'une autre conversation" do
    tiers = User.create!(email_address: "tiers-citation@exemple.org", password: "motdepasse-123", first_name: "Tiers", last_name: "Exemple")
    Membership.create!(user: tiers, hub: @hub, role: "member")
    privee = PingConversation.one_on_one(hub: @hub, users: [ @autre, tiers ])
    secret = privee.ping_messages.create!(creator: @autre, body: "Code du portail : secret")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])

    # L'API ne stocke pas un id d'ailleurs.
    post "/api/v1/my/messaging/pings/#{conv.id}/messages", params: { body: "Et ça ?", reply_to_id: secret.id }, headers: ORIGINE, as: :json
    assert_nil conv.ping_messages.order(:id).last.reply_to_id

    # Le modèle refuse une citation d'une autre conversation.
    hors = conv.ping_messages.new(creator: @moi, body: "Intrus", reply_to: secret)
    assert_not hors.valid?
    assert hors.errors.of_kind?(:reply_to, :invalid)

    # Une citation stockée avant la borne ne s'affiche pas dans le fil.
    ancien = conv.ping_messages.create!(creator: @moi, body: "Avant la borne")
    ancien.update_columns(reply_to_id: secret.id)
    get "/api/v1/my/messaging/pings/#{conv.id}"
    assert_response :success
    assert_nil json["messages"].find { _1["id"] == ancien.id }["reponse_a"]
    assert_not_includes response.body, "secret"
  end

  test "une ligne de salon ne cite pas une ligne d'un autre salon, même stockée" do
    ailleurs = Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Compta", kind: "circle", creator: @autre, access: "invite_only")
      p.project_memberships.create!(user: @autre)
      p.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording.recordable.lines.create!(creator: @autre, body: "Ligne secrète")
    end
    hors = Current.set(user: @moi, hub: @hub) { @salon.recordable.lines.new(creator: @moi, body: "Intrus", reply_to: ailleurs) }
    assert_not hors.valid?

    mienne = dire("Avant la borne", auteur: @moi)
    mienne.update_columns(reply_to_id: ailleurs.id)
    assert_nil dans_le_fil(mienne)["reponse_a"]
    assert_not_includes response.body, "secrète"
  end

  test "la citation nomme l'auteur par son prénom, comme la v1" do
    sienne = dire("On plante samedi ?")
    post "/api/v1/my/messaging/channels/#{@salon.id}/messages", params: { body: "Oui", reply_to_id: sienne.id }, headers: ORIGINE, as: :json
    assert_equal @autre.display_name, json.dig("message", "reponse_a", "auteur")
  end

  test "un ping dont je ne suis pas : 404 pour chaque geste" do
    tiers = User.create!(email_address: "tiers-gestes@exemple.org", password: "motdepasse-123", first_name: "Tiers", last_name: "Exemple")
    Membership.create!(user: tiers, hub: @hub, role: "member")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @autre, tiers ])
    sien = conv.ping_messages.create!(creator: @autre, body: "Privé")
    url = "/api/v1/pings/#{conv.id}/messages/#{sien.id}"

    patch url, params: { body: "Intrus" }, headers: ORIGINE, as: :json
    assert_response :not_found
    delete url, headers: ORIGINE, as: :json
    assert_response :not_found
    post "#{url}/boost", params: { content: "👀" }, headers: ORIGINE, as: :json
    assert_response :not_found
    delete "#{url}/preview", headers: ORIGINE, as: :json
    assert_response :not_found
    post "/api/v1/my/messaging/pings/#{conv.id}/messages", params: { body: "Intrus", reply_to_id: sien.id }, headers: ORIGINE, as: :json
    assert_response :not_found
    assert_equal "Privé", sien.reload.body
    assert_empty sien.boosts
  end
end
