require "test_helper"

# « Garder de côté » (Michael, 2026-11-04, le « Save for later » de Slack) : une
# marque personnelle sur un message de salon ou un message direct, et « Créer une
# tâche » qui en fait un rappel de « Mes tâches ». Les gestes passent par l'API
# (/my/saved_messages) ; la liste est la vue « Gardés de côté » de la Messagerie
# React, et le lien du rappel de « Mes tâches » est la seule porte v1.
class SavedMessagesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @moi)
    @projet.project_memberships.create!(user: @moi)
    @projet.project_memberships.create!(user: @autre)
    @salon = @projet.install_tool!(kind: "campfire", name: "Chat", creator: @moi).root_recording
    @ligne = @salon.recordable.lines.create!(creator: @autre, body: "Peux-tu commander les poiriers avant vendredi ?")
    @ping = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    @direct = @ping.ping_messages.create!(creator: @autre, body: "Envoie-moi le devis de Erpent")
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def entetes(user = @moi) = { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: @hub, name: "gardes").raw_token}" }

  test "on ne garde pas un message qu'on ne peut pas lire" do
    # Un salon d'un AUTRE hub : la lecture d'un projet du hub est ouverte à
    # tout membre (#1170), mais pas au-delà.
    ailleurs = Project.create!(hub: hubs(:catalunya), name: "Secret", kind: "circle", creator: @autre)
    ailleurs.project_memberships.create!(user: @autre)
    salon = ailleurs.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording
    ligne = salon.recordable.lines.create!(creator: @autre, body: "Privé")
    post "/api/v1/my/saved_messages", params: { kind: "campfire", message_id: ligne.id }, headers: entetes, as: :json
    assert_response :not_found

    tiers = User.where.not(id: [ @moi.id, @autre.id ]).first
    Membership.find_or_create_by!(user: tiers, hub: @hub) { |m| m.role = "member" }
    autre_ping = PingConversation.one_on_one(hub: @hub, users: [ @autre, tiers ])
    message = autre_ping.ping_messages.create!(creator: @autre, body: "Entre nous")
    post "/api/v1/my/saved_messages", params: { kind: "ping", message_id: message.id }, headers: entetes, as: :json
    assert_response :not_found
    assert_equal 0, SavedMessage.count
  end

  test "créer une tâche : un rappel de Mes tâches qui ramène au message" do
    garde = SavedMessage.keep!(@moi, @hub, @ligne)
    post "/api/v1/my/saved_messages/#{garde.id}/task", headers: entetes, as: :json
    assert_response :created
    rappel = PersonalReminder.sole
    assert_equal [ @moi, @hub, "Peux-tu commander les poiriers avant vendredi ?" ], [ rappel.user, rappel.hub, rappel.title ]
    assert garde.reload.completed?
    assert_equal rappel, garde.personal_reminder

    get my_tasks_path(ancienne: 1)
    assert_select "[data-testid=my-reminder] [data-testid=my-reminder-message][href=?]", saved_message_path(garde)

    # Deux fois, un seul rappel.
    post "/api/v1/my/saved_messages/#{garde.id}/task", headers: entetes, as: :json
    assert_equal 1, PersonalReminder.count

    # Le rappel supprimé, la marque reste (sans tâche).
    rappel.destroy!
    assert_nil garde.reload.personal_reminder_id
  end

  # Le lien « Voir le message » du rappel : la seule adresse v1 qui reste de
  # « Gardés de côté » (`/messaging/saved/:id`), et elle mène à la Messagerie React.
  test "le lien du rappel rouvre le message dans la Messagerie React" do
    garde = SavedMessage.keep!(@moi, @hub, @ligne)
    get saved_message_path(garde)
    assert_redirected_to Messagerie::Liens.salon(@salon, message: @ligne.id)

    garde_direct = SavedMessage.keep!(@moi, @hub, @direct)
    get saved_message_path(garde_direct)
    assert_redirected_to Messagerie::Liens.direct(@ping, message: @direct.id)
  end

  test "une réponse restée dans son fil rouvre le fil de sa racine" do
    reponse = @salon.recordable.lines.create!(creator: @autre, body: "Oui, jeudi", thread_parent: @ligne, also_in_channel: false)
    get saved_message_path(SavedMessage.keep!(@moi, @hub, reponse))
    assert_redirected_to Messagerie::Liens.fil("channel", @salon, @ligne.id)
  end

  test "le lien d'un salon devenu inaccessible, ou d'une marque d'autrui, ne montre rien" do
    garde = SavedMessage.keep!(@moi, @hub, @ligne)
    @salon.trash!
    get saved_message_path(garde)
    assert_redirected_to Messagerie::Liens.gardes

    sign_in_as @autre
    post switch_hub_path(@hub)
    get saved_message_path(garde)
    assert_response :not_found, "la marque est à soi : celle d'un autre ne s'ouvre pas"
  end

  test "supprimer le message emporte la marque" do
    SavedMessage.keep!(@moi, @hub, @ligne)
    @ligne.destroy!
    assert_equal 0, SavedMessage.count
  end

  test "API : garder, lister, traiter, en faire une tâche, retirer" do
    entetes = entetes()
    post "/api/v1/my/saved_messages", params: { kind: "ping", message_id: @direct.id }, headers: entetes, as: :json
    assert_response :created
    corps = response.parsed_body["saved_message"]
    assert_equal [ "ping", @direct.id, @ping.id, false ], corps.values_at("kind", "message_id", "channel_id", "completed")
    assert_equal "Envoie-moi le devis de Erpent", corps["excerpt"]
    id = corps["id"]

    post "/api/v1/my/saved_messages", params: { kind: "campfire", message_id: @ligne.id }, headers: entetes, as: :json
    assert_response :created
    assert_equal @salon.id, response.parsed_body.dig("saved_message", "channel_id")

    get "/api/v1/my/saved_messages", headers: entetes
    assert_equal 2, response.parsed_body["saved_messages"].size

    patch "/api/v1/my/saved_messages/#{id}", params: { saved_message: { completed: true } }, headers: entetes, as: :json
    assert_equal true, response.parsed_body.dig("saved_message", "completed")
    get "/api/v1/my/saved_messages", params: { status: "completed" }, headers: entetes
    assert_equal [ id ], response.parsed_body["saved_messages"].map { |s| s["id"] }

    post "/api/v1/my/saved_messages/#{id}/task", headers: entetes, as: :json
    assert_response :created
    assert_equal "Envoie-moi le devis de Erpent", response.parsed_body.dig("personal_reminder", "title")

    delete "/api/v1/my/saved_messages/#{id}", headers: entetes
    assert_response :no_content
    assert_equal 1, SavedMessage.count

    autre = { "Authorization" => "Bearer #{ApiToken.create!(user: @autre, hub: @hub, name: "gardes").raw_token}" }
    get "/api/v1/my/saved_messages/#{SavedMessage.sole.id}", headers: autre
    assert_response :not_found
  end
end
