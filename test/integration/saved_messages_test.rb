require "test_helper"

# « Garder de côté » (Michael, 2026-11-04, le « Save for later » de Slack) : une
# marque personnelle sur un message de salon ou un message direct, et « Créer une
# tâche » qui en fait un rappel de « Mes tâches ». Les gestes passent par l'API
# (/my/saved_messages) ; la liste est la vue « Gardés de côté » de la Messagerie
# React, et le lien du rappel de « Mes tâches » est la seule porte v1.
class SavedMessagesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    [ @me, @other_one ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @me)
    @project.project_memberships.create!(user: @me)
    @project.project_memberships.create!(user: @other_one)
    @channel = @project.install_tool!(kind: "campfire", name: "Chat", creator: @me).root_recording
    @row = @channel.recordable.lines.create!(creator: @other_one, body: "Peux-tu commander les poiriers avant vendredi ?")
    @ping = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    @direct = @ping.ping_messages.create!(creator: @other_one, body: "Envoie-moi le devis de Erpent")
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def request_headers(user = @me) = { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: @hub, name: "gardes").raw_token}" }

  test "on ne garde pas un message qu'on ne peut pas lire" do
    # Un salon d'un AUTRE hub : la lecture d'un projet du hub est ouverte à
    # tout membre (#1170), mais pas au-delà.
    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Secret", kind: "circle", creator: @other_one)
    elsewhere.project_memberships.create!(user: @other_one)
    channel = elsewhere.install_tool!(kind: "campfire", name: "Chat", creator: @other_one).root_recording
    row = channel.recordable.lines.create!(creator: @other_one, body: "Privé")
    post "/api/v1/my/saved_messages", params: { kind: "campfire", message_id: row.id }, headers: request_headers, as: :json
    assert_response :not_found

    third_party = User.where.not(id: [ @me.id, @other_one.id ]).first
    Membership.find_or_create_by!(user: third_party, hub: @hub) { |m| m.role = "member" }
    other_ping = PingConversation.one_on_one(hub: @hub, users: [ @other_one, third_party ])
    message = other_ping.ping_messages.create!(creator: @other_one, body: "Entre nous")
    post "/api/v1/my/saved_messages", params: { kind: "ping", message_id: message.id }, headers: request_headers, as: :json
    assert_response :not_found
    assert_equal 0, SavedMessage.count
  end

  test "créer une tâche : un rappel de Mes tâches qui ramène au message" do
    guard = SavedMessage.keep!(@me, @hub, @row)
    post "/api/v1/my/saved_messages/#{guard.id}/task", headers: request_headers, as: :json
    assert_response :created
    reminder = PersonalReminder.sole
    assert_equal [ @me, @hub, "Peux-tu commander les poiriers avant vendredi ?" ], [ reminder.user, reminder.hub, reminder.title ]
    assert guard.reload.completed?
    assert_equal reminder, guard.personal_reminder

    get my_tasks_path(ancienne: 1)
    assert_select "[data-testid=my-reminder] [data-testid=my-reminder-message][href=?]", saved_message_path(guard)

    # Deux fois, un seul rappel.
    post "/api/v1/my/saved_messages/#{guard.id}/task", headers: request_headers, as: :json
    assert_equal 1, PersonalReminder.count

    # Le rappel supprimé, la marque reste (sans tâche).
    reminder.destroy!
    assert_nil guard.reload.personal_reminder_id
  end

  # Le lien « Voir le message » du rappel : la seule adresse v1 qui reste de
  # « Gardés de côté » (`/messaging/saved/:id`), et elle mène à la Messagerie React.
  test "le lien du rappel rouvre le message dans la Messagerie React" do
    guard = SavedMessage.keep!(@me, @hub, @row)
    get saved_message_path(guard)
    assert_redirected_to MessagingHub::Links.room(@channel, message: @row.id)

    direct_guard = SavedMessage.keep!(@me, @hub, @direct)
    get saved_message_path(direct_guard)
    assert_redirected_to MessagingHub::Links.direct(@ping, message: @direct.id)
  end

  test "une réponse restée dans son fil rouvre le fil de sa racine" do
    answer = @channel.recordable.lines.create!(creator: @other_one, body: "Oui, jeudi", thread_parent: @row, also_in_channel: false)
    get saved_message_path(SavedMessage.keep!(@me, @hub, answer))
    assert_redirected_to MessagingHub::Links.thread("channel", @channel, @row.id)
  end

  test "le lien d'un salon devenu inaccessible, ou d'une marque d'autrui, ne montre rien" do
    guard = SavedMessage.keep!(@me, @hub, @row)
    @channel.trash!
    get saved_message_path(guard)
    assert_redirected_to MessagingHub::Links.saved_items

    sign_in_as @other_one
    post switch_hub_path(@hub)
    get saved_message_path(guard)
    assert_response :not_found, "la marque est à soi : celle d'un autre ne s'ouvre pas"
  end

  test "supprimer le message emporte la marque" do
    SavedMessage.keep!(@me, @hub, @row)
    @row.destroy!
    assert_equal 0, SavedMessage.count
  end

  test "API : garder, lister, traiter, en faire une tâche, retirer" do
    headers = request_headers()
    post "/api/v1/my/saved_messages", params: { kind: "ping", message_id: @direct.id }, headers: headers, as: :json
    assert_response :created
    body = response.parsed_body["saved_message"]
    assert_equal [ "ping", @direct.id, @ping.id, false ], body.values_at("kind", "message_id", "channel_id", "completed")
    assert_equal "Envoie-moi le devis de Erpent", body["excerpt"]
    id = body["id"]

    post "/api/v1/my/saved_messages", params: { kind: "campfire", message_id: @row.id }, headers: headers, as: :json
    assert_response :created
    assert_equal @channel.id, response.parsed_body.dig("saved_message", "channel_id")

    get "/api/v1/my/saved_messages", headers: headers
    assert_equal 2, response.parsed_body["saved_messages"].size

    patch "/api/v1/my/saved_messages/#{id}", params: { saved_message: { completed: true } }, headers: headers, as: :json
    assert_equal true, response.parsed_body.dig("saved_message", "completed")
    get "/api/v1/my/saved_messages", params: { status: "completed" }, headers: headers
    assert_equal [ id ], response.parsed_body["saved_messages"].map { |s| s["id"] }

    post "/api/v1/my/saved_messages/#{id}/task", headers: headers, as: :json
    assert_response :created
    assert_equal "Envoie-moi le devis de Erpent", response.parsed_body.dig("personal_reminder", "title")

    delete "/api/v1/my/saved_messages/#{id}", headers: headers
    assert_response :no_content
    assert_equal 1, SavedMessage.count

    other = { "Authorization" => "Bearer #{ApiToken.create!(user: @other_one, hub: @hub, name: "gardes").raw_token}" }
    get "/api/v1/my/saved_messages/#{SavedMessage.sole.id}", headers: other
    assert_response :not_found
  end
end
