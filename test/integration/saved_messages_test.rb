require "test_helper"

# « Garder de côté » (Michael, 2026-11-04, le « Save for later » de Slack) : une
# marque personnelle sur un message de salon ou un message direct, une entrée
# « Gardés de côté » dans la colonne de la Messagerie avec ses deux onglets, et
# « Créer une tâche » qui en fait un rappel de « Mes tâches ». Côté API :
# /my/saved_messages.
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

  test "garder une ligne de salon depuis son menu, la retrouver, la traiter" do
    get menu_campfire_campfire_line_path(@salon, @ligne)
    assert_select "[data-testid=campfire-line-save][data-state=off]", text: "Garder de côté"

    post saved_messages_path(kind: "campfire", message_id: @ligne.id)
    garde = SavedMessage.sole
    assert_equal [ @moi, @hub, @ligne ], [ garde.user, garde.hub, garde.message ]
    assert_not garde.completed?

    get menu_campfire_campfire_line_path(@salon, @ligne)
    assert_select "[data-testid=campfire-line-save][data-state=on]", text: "Ne plus garder de côté"
    get messagerie_salon_path(@salon)
    assert_select "#campfire_line_#{@ligne.id} [data-testid=message-garde]", text: /Gardé de côté/
    assert_select "[data-testid=messagerie-entree-gardes] [data-testid=messagerie-gardes-compte]", text: "1"

    get messagerie_saved_path
    assert_select "[data-testid=messagerie-garde]", 1
    assert_select "[data-testid=messagerie-garde-extrait]", text: /commander les poiriers/
    assert_select "[data-testid=messagerie-garde-lien][href=?]",
                  messagerie_salon_path(@salon, autour: @ligne.id, anchor: "campfire_line_#{@ligne.id}")

    patch complete_saved_message_path(garde)
    assert garde.reload.completed?
    get messagerie_saved_path
    assert_select "[data-testid=messagerie-garde]", 0
    assert_select "[data-testid=messagerie-gardes-vide]"
    get messagerie_saved_path(status: "completed")
    assert_select "[data-testid=messagerie-garde]", 1
    assert_select "[data-testid=messagerie-garde-rouvrir]"

    # Garder de nouveau un message traité le remet à traiter.
    post saved_messages_path(kind: "campfire", message_id: @ligne.id)
    assert_not garde.reload.completed?
    assert_equal 1, SavedMessage.count
  end

  test "un message direct, et personne d'autre ne voit la marque" do
    get messagerie_ping_path(@ping)
    assert_select "[data-testid=ping-message-save][data-state=off]"
    post saved_messages_path(kind: "ping", message_id: @direct.id)
    get messagerie_ping_path(@ping)
    assert_select "##{@direct.dom_id} [data-testid=message-garde]"
    get messagerie_saved_path
    assert_select "[data-testid=messagerie-garde-lien][href=?]", messagerie_ping_path(@ping, anchor: @direct.dom_id)

    sign_in_as @autre
    post switch_hub_path(@hub)
    get messagerie_ping_path(@ping)
    assert_select "[data-testid=message-garde]", 0
    get messagerie_saved_path
    assert_select "[data-testid=messagerie-garde]", 0
    garde = SavedMessage.sole
    patch complete_saved_message_path(garde)
    assert_response :not_found
    assert_not garde.reload.completed?
  end

  test "on ne garde pas un message qu'on ne peut pas lire" do
    # Un salon d'un AUTRE hub : la lecture d'un projet du hub est ouverte à
    # tout membre (#1170), mais pas au-delà.
    ailleurs = Project.create!(hub: hubs(:catalunya), name: "Secret", kind: "circle", creator: @autre)
    ailleurs.project_memberships.create!(user: @autre)
    salon = ailleurs.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording
    ligne = salon.recordable.lines.create!(creator: @autre, body: "Privé")
    post saved_messages_path(kind: "campfire", message_id: ligne.id)
    assert_response :not_found

    tiers = User.where.not(id: [ @moi.id, @autre.id ]).first
    Membership.find_or_create_by!(user: tiers, hub: @hub) { |m| m.role = "member" }
    autre_ping = PingConversation.one_on_one(hub: @hub, users: [ @autre, tiers ])
    message = autre_ping.ping_messages.create!(creator: @autre, body: "Entre nous")
    post saved_messages_path(kind: "ping", message_id: message.id)
    assert_response :not_found
    assert_equal 0, SavedMessage.count
  end

  test "créer une tâche : un rappel de Mes tâches qui ramène au message" do
    garde = SavedMessage.keep!(@moi, @hub, @ligne)
    post saved_message_task_path(garde)
    rappel = PersonalReminder.sole
    assert_equal [ @moi, @hub, "Peux-tu commander les poiriers avant vendredi ?" ], [ rappel.user, rappel.hub, rappel.title ]
    assert garde.reload.completed?
    assert_equal rappel, garde.personal_reminder

    get my_tasks_path
    assert_select "[data-testid=my-reminder] [data-testid=my-reminder-message][href=?]", saved_message_path(garde)
    get saved_message_path(garde)
    assert_redirected_to messagerie_salon_path(@salon, autour: @ligne.id, anchor: "campfire_line_#{@ligne.id}")

    # Deux fois, un seul rappel.
    post saved_message_task_path(garde)
    assert_equal 1, PersonalReminder.count

    # Le rappel supprimé, la marque reste (sans tâche).
    rappel.destroy!
    assert_nil garde.reload.personal_reminder_id
  end

  test "supprimer le message emporte la marque" do
    SavedMessage.keep!(@moi, @hub, @ligne)
    @ligne.destroy!
    assert_equal 0, SavedMessage.count
  end

  test "l'entrée de la colonne est toujours là" do
    get messagerie_fils_path
    assert_select "[data-testid=messagerie-entree-gardes]", text: /Gardés de côté/
    assert_select "[data-testid=messagerie-gardes-compte]", 0
  end

  test "API : garder, lister, traiter, en faire une tâche, retirer" do
    entetes = { "Authorization" => "Bearer #{ApiToken.create!(user: @moi, hub: @hub, name: "gardes").raw_token}" }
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
