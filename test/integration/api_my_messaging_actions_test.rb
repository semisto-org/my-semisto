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
class ApiMyMessagingActionsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze
  LINK = "https://exemple.org/verger".freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    [ @me, @other_one ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    memberships(:one_wallonie).update_column(:role, "member")
    @admin = User.create!(email_address: "admin-gestes@exemple.org", password: "motdepasse-123", first_name: "Alix", last_name: "Exemple")
    Membership.create!(user: @admin, hub: @hub, role: "admin")
    @projet = Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @other_one, access: "invite_only")
      p.project_memberships.create!(user: @other_one)
      p.project_memberships.create!(user: @me)
      p
    end
    @channel = Current.set(user: @other_one, hub: @hub) { @projet.install_tool!(kind: "campfire", name: "Chat", creator: @other_one).root_recording }
    sign_in(@me)
  end

  def sign_in(user)
    delete session_path if Current.session
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def say(text, auteur: @other_one)
    Current.set(user: auteur, hub: @hub) { @channel.recordable.lines.create!(creator: auteur, body: text) }
  end

  def json = JSON.parse(response.body)
  def fil = (get("/api/v1/my/messaging/channels/#{@channel.id}") && json["messages"])
  def in_thread(row) = fil.find { _1["id"] == row.id }
  def row_url(row) = "/api/v1/recordings/#{@channel.id}/lines/#{row.id}"

  test "le fil dit ce que je peux faire de chaque message, et ce qui s'y est fait" do
    own = say("On plante samedi ?")
    mine = say("Oui, à 9 h.", auteur: @me)
    Current.set(user: @me, hub: @hub) { own.boost!(booster: @me, content: "🌱") }
    Current.set(user: @other_one, hub: @hub) { mine.boost!(booster: @other_one, content: "👍") }

    s = in_thread(own)
    assert_equal [ [ "🌱", @me.full_name, true ] ], s["boosts"].map { [ _1["contenu"], _1.dig("auteur", "name"), _1["mien"] ] }
    assert_not s["editable"]
    assert_not s["destroyable"]
    assert_not s["apercu_masquable"]
    m = in_thread(mine)
    assert m["editable"]
    assert m["destroyable"]
    assert m["apercu_masquable"]
    assert_equal [ false ], m["boosts"].map { _1["mien"] }
    assert_nil m["reponse_a"]
  end

  test "l'auteur corrige et supprime sa ligne ; un autre membre ne touche pas à celle d'autrui" do
    own = say("On plante samedi ?")
    mine = say("Brouillon", auteur: @me)

    patch row_url(mine), params: { body: "Corrigé" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal "Corrigé", in_thread(mine)["corps"]

    patch row_url(own), params: { body: "Piraté" }, headers: ORIGIN, as: :json
    assert_response :forbidden
    delete row_url(own), headers: ORIGIN, as: :json
    assert_response :forbidden
    assert_equal "On plante samedi ?", own.reload.body

    delete row_url(mine), headers: ORIGIN, as: :json
    assert_response :no_content
    assert_not CampfireLine.exists?(mine.id)
  end

  test "l'admin du hub supprime la ligne d'autrui, sans pouvoir la réécrire" do
    Current.set(user: @other_one, hub: @hub) { @projet.project_memberships.create!(user: @admin) }
    own = say("Donnée sensible")
    sign_in(@admin)

    s = in_thread(own)
    assert s["destroyable"]
    assert_not s["editable"]

    patch row_url(own), params: { body: "Réécrit" }, headers: ORIGIN, as: :json
    assert_response :forbidden
    delete row_url(own), headers: ORIGIN, as: :json
    assert_response :no_content
    assert_not CampfireLine.exists?(own.id)
  end

  test "réagir : ajouter puis retirer la sienne ; celle d'un autre ne se retire pas" do
    own = say("On plante samedi ?")
    post "#{row_url(own)}/boost", params: { content: "🚀" }, headers: ORIGIN, as: :json
    assert_response :created
    boost = in_thread(own)["boosts"].sole
    assert_equal [ "🚀", true ], [ boost["contenu"], boost["mien"] ]

    sign_in(@other_one)
    delete "#{row_url(own)}/boost", params: { boost_id: boost["id"] }, headers: ORIGIN, as: :json
    assert_response :forbidden

    sign_in(@me)
    delete "#{row_url(own)}/boost", params: { boost_id: boost["id"] }, headers: ORIGIN, as: :json
    assert_response :success
    assert_empty in_thread(own)["boosts"]
  end

  test "répondre en citant : la citation vient de ce salon, pas d'ailleurs" do
    own = say("On plante samedi ?")
    elsewhere = Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Compta", kind: "circle", creator: @other_one, access: "invite_only")
      p.project_memberships.create!(user: @other_one)
      p.install_tool!(kind: "campfire", name: "Chat", creator: @other_one).root_recording.recordable.lines.create!(creator: @other_one, body: "Secret")
    end

    post "/api/v1/my/messaging/channels/#{@channel.id}/messages", params: { body: "Oui !", reply_to_id: own.id }, headers: ORIGIN, as: :json
    assert_response :created
    assert_equal({ "id" => own.id, "auteur" => @other_one.display_name, "extrait" => "On plante samedi ?" }, json.dig("message", "reponse_a"))

    post "/api/v1/my/messaging/channels/#{@channel.id}/messages", params: { body: "Et ça ?", reply_to_id: elsewhere.id }, headers: ORIGIN, as: :json
    assert_response :created
    assert_nil json.dig("message", "reponse_a")
    assert_nil CampfireLine.find(json.dig("message", "id")).reply_to_id
  end

  test "masquer l'aperçu de son lien : la carte part pour tout le monde, le lien reste" do
    preview = LinkPreview.create!(url: LINK, url_digest: LinkPreview.digest(LINK), status: "ready", title: "Le verger", site_name: "Exemple")
    mine = say("Regarde #{LINK}", auteur: @me)
    mine.update_columns(link_preview_id: preview.id)
    own = say("Et #{LINK}")
    own.update_columns(link_preview_id: preview.id)

    assert_equal [ [ LINK, "Le verger", "Exemple" ] ], in_thread(mine)["apercus"].map { _1.values_at("url", "titre", "site") }

    delete "#{row_url(own)}/preview", headers: ORIGIN, as: :json
    assert_response :forbidden
    delete "#{row_url(mine)}/preview", headers: ORIGIN, as: :json
    assert_response :no_content
    assert mine.reload.link_preview_masque?
    assert_empty in_thread(mine)["apercus"]
    assert_includes in_thread(mine)["corps"], LINK
  end

  test "un message écrit en texte riche dans la v1 se modifie, et l'éditeur reçoit son HTML" do
    rich = Current.set(user: @me, hub: @hub) { @channel.recordable.lines.create!(creator: @me, rich_body: "<p><strong>Gras</strong></p>") }
    m = in_thread(rich)
    assert m["editable"]
    assert m["destroyable"]
    assert_includes m["corps_edition"], "<strong>Gras</strong>"
  end

  test "salon d'un projet archivé : ni réaction, ni retouche, ni masquage ; supprimer le sien reste permis" do
    own = say("On plante samedi ?")
    mine = say("Oui #{LINK}", auteur: @me)
    Current.set(user: @me, hub: @hub) { own.boost!(booster: @me, content: "🌱") }
    boost = own.boosts.sole
    @projet.update_columns(status: "archived")

    m = in_thread(mine)
    assert_not m["editable"]
    assert_not m["apercu_masquable"]
    assert m["destroyable"]

    assert_no_difference -> { Boost.count } do
      post "#{row_url(own)}/boost", params: { content: "🚀" }, headers: ORIGIN, as: :json
    end
    assert_response :forbidden
    assert_equal "read_only_project", json.dig("error", "code")
    delete "#{row_url(own)}/boost", params: { boost_id: boost.id }, headers: ORIGIN, as: :json
    assert_equal "read_only_project", json.dig("error", "code")
    patch row_url(mine), params: { body: "Corrigé" }, headers: ORIGIN, as: :json
    assert_equal "read_only_project", json.dig("error", "code")
    delete "#{row_url(mine)}/preview", headers: ORIGIN, as: :json
    assert_equal "read_only_project", json.dig("error", "code")
    assert_not mine.reload.link_preview_masque?

    delete row_url(mine), headers: ORIGIN, as: :json
    assert_response :no_content
    assert_not CampfireLine.exists?(mine.id)
  end

  test "un salon d'un autre hub, ou sans la même origine : rien ne passe" do
    mine = say("Brouillon", auteur: @me)
    elsewhere = hubs(:catalunya)
    Membership.find_or_create_by!(user: @me, hub: elsewhere) { |m| m.role = "member" }
    other_hub = { "X-Hub-Id" => elsewhere.id.to_s, **ORIGIN }

    patch row_url(mine), params: { body: "Ailleurs" }, headers: other_hub, as: :json
    assert_response :not_found
    post "#{row_url(mine)}/boost", params: { content: "🚀" }, headers: other_hub, as: :json
    assert_response :not_found
    delete row_url(mine), headers: other_hub, as: :json
    assert_response :not_found

    delete row_url(mine), as: :json
    assert_response :forbidden
    assert_equal "cross_origin", json.dig("error", "code")
    assert CampfireLine.exists?(mine.id)
  end

  test "message direct : corriger, réagir, citer, masquer, supprimer le sien ; l'admin n'y supprime rien d'autrui" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    own = conv.ping_messages.create!(creator: @other_one, body: "Tu as la clé ?")
    url = ->(m) { "/api/v1/pings/#{conv.id}/messages/#{m.id}" }

    post "/api/v1/my/messaging/pings/#{conv.id}/messages", params: { body: "Oui #{LINK}", reply_to_id: own.id }, headers: ORIGIN, as: :json
    assert_response :created
    mine = PingMessage.find(json.dig("message", "id"))
    assert_equal own.id, json.dig("message", "reponse_a", "id")
    assert json.dig("message", "editable")
    assert json.dig("message", "destroyable")

    get "/api/v1/my/messaging/pings/#{conv.id}"
    s = json["messages"].find { _1["id"] == own.id }
    assert_not s["editable"]
    assert_not s["destroyable"]

    patch url.(mine), params: { body: "Oui, dans la boîte" }, headers: ORIGIN, as: :json
    assert_response :success
    patch url.(own), params: { body: "Piraté" }, headers: ORIGIN, as: :json
    assert_response :forbidden
    post "#{url.(own)}/boost", params: { content: "👍" }, headers: ORIGIN, as: :json
    assert_response :created
    delete "#{url.(own)}/preview", headers: ORIGIN, as: :json
    assert_response :forbidden
    delete "#{url.(mine)}/preview", headers: ORIGIN, as: :json
    assert_response :no_content
    assert mine.reload.link_preview_masque?

    get "/api/v1/my/messaging/pings/#{conv.id}"
    assert_equal [ "👍" ], json["messages"].find { _1["id"] == own.id }["boosts"].map { _1["contenu"] }
    assert_equal "Oui, dans la boîte", json["messages"].find { _1["id"] == mine.id }["corps"]

    delete url.(mine), headers: ORIGIN, as: :json
    assert_response :no_content
    assert_not PingMessage.exists?(mine.id)

    group = PingConversation.create!(hub: @hub, name: "Groupe")
    [ @me, @admin, @other_one ].each { |u| group.ping_participants.create!(user: u) }
    at_me = group.ping_messages.create!(creator: @me, body: "Coucou")
    sign_in(@admin)
    get "/api/v1/my/messaging/pings/#{group.id}"
    assert_not json["messages"].find { _1["id"] == at_me.id }["destroyable"]
    delete "/api/v1/pings/#{group.id}/messages/#{at_me.id}", headers: ORIGIN, as: :json
    assert_response :forbidden
  end

  test "une citation ne fait jamais lire un ping d'une autre conversation" do
    third_party = User.create!(email_address: "tiers-citation@exemple.org", password: "motdepasse-123", first_name: "Tiers", last_name: "Exemple")
    Membership.create!(user: third_party, hub: @hub, role: "member")
    private = PingConversation.one_on_one(hub: @hub, users: [ @other_one, third_party ])
    secret = private.ping_messages.create!(creator: @other_one, body: "Code du portail : secret")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])

    # L'API ne stocke pas un id d'ailleurs.
    post "/api/v1/my/messaging/pings/#{conv.id}/messages", params: { body: "Et ça ?", reply_to_id: secret.id }, headers: ORIGIN, as: :json
    assert_nil conv.ping_messages.order(:id).last.reply_to_id

    # Le modèle refuse une citation d'une autre conversation.
    outside = conv.ping_messages.new(creator: @me, body: "Intrus", reply_to: secret)
    assert_not outside.valid?
    assert outside.errors.of_kind?(:reply_to, :invalid)

    # Une citation stockée avant la borne ne s'affiche pas dans le fil.
    former = conv.ping_messages.create!(creator: @me, body: "Avant la borne")
    former.update_columns(reply_to_id: secret.id)
    get "/api/v1/my/messaging/pings/#{conv.id}"
    assert_response :success
    assert_nil json["messages"].find { _1["id"] == former.id }["reponse_a"]
    assert_not_includes response.body, "secret"
  end

  test "une ligne de salon ne cite pas une ligne d'un autre salon, même stockée" do
    elsewhere = Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Compta", kind: "circle", creator: @other_one, access: "invite_only")
      p.project_memberships.create!(user: @other_one)
      p.install_tool!(kind: "campfire", name: "Chat", creator: @other_one).root_recording.recordable.lines.create!(creator: @other_one, body: "Ligne secrète")
    end
    outside = Current.set(user: @me, hub: @hub) { @channel.recordable.lines.new(creator: @me, body: "Intrus", reply_to: elsewhere) }
    assert_not outside.valid?

    mine = say("Avant la borne", auteur: @me)
    mine.update_columns(reply_to_id: elsewhere.id)
    assert_nil in_thread(mine)["reponse_a"]
    assert_not_includes response.body, "secrète"
  end

  test "la citation nomme l'auteur par son prénom, comme la v1" do
    own = say("On plante samedi ?")
    post "/api/v1/my/messaging/channels/#{@channel.id}/messages", params: { body: "Oui", reply_to_id: own.id }, headers: ORIGIN, as: :json
    assert_equal @other_one.display_name, json.dig("message", "reponse_a", "auteur")
  end

  test "un ping dont je ne suis pas : 404 pour chaque geste" do
    third_party = User.create!(email_address: "tiers-gestes@exemple.org", password: "motdepasse-123", first_name: "Tiers", last_name: "Exemple")
    Membership.create!(user: third_party, hub: @hub, role: "member")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @other_one, third_party ])
    own = conv.ping_messages.create!(creator: @other_one, body: "Privé")
    url = "/api/v1/pings/#{conv.id}/messages/#{own.id}"

    patch url, params: { body: "Intrus" }, headers: ORIGIN, as: :json
    assert_response :not_found
    delete url, headers: ORIGIN, as: :json
    assert_response :not_found
    post "#{url}/boost", params: { content: "👀" }, headers: ORIGIN, as: :json
    assert_response :not_found
    delete "#{url}/preview", headers: ORIGIN, as: :json
    assert_response :not_found
    post "/api/v1/my/messaging/pings/#{conv.id}/messages", params: { body: "Intrus", reply_to_id: own.id }, headers: ORIGIN, as: :json
    assert_response :not_found
    assert_equal "Privé", own.reload.body
    assert_empty own.boosts
  end
end
