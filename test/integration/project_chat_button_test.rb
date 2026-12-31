require "test_helper"

# LE CHAT DU PROJET SORT DU DOCK (Michael, 2026-10-05).
#
# « Les outils chat ne devraient plus être affichés dans les projets en tant
# qu'outil. […] Pour chaque projet on doit pouvoir activer ou non le chat, et ça
# doit être visible très clairement. Et on doit accéder rapidement à la
# chatroom du projet ou aux différentes chatrooms. »
#
# Ses réponses aux questions du même jour : tous les membres peuvent activer ou
# désactiver ; activer un projet sans salon en crée un ; les projets neufs
# naissent SANS chat.
class ProjectChatButtonTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    [ @me, @other_one ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
    end
    sign_in_as @me
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @other_one)
    @project.project_memberships.create!(user: @other_one)
    @project.project_memberships.create!(user: @me)
  end

  test "un salon n'a plus de tuile dans le dock : il passe au bouton Chat" do
    @project.install_tool!(kind: "message_board", creator: @other_one)
    channel = @project.install_tool!(kind: "campfire", creator: @other_one)

    get project_path(@project, ancienne: 1)

    assert_response :success
    assert_select ".tn-tools-grid a[href='#{campfire_path(channel.root_recording)}']", 0
    assert_select "[data-testid='tile-campfire-unread']", 0
    # Un seul salon : le bouton y mène tout droit, dans la Messagerie.
    assert_select "[data-testid='project-chat'][data-state='on']"
    assert_select "a[data-testid='project-chat-open'][href='#{MessagingHub::Links.room(channel.root_recording)}']"
  end

  test "plusieurs salons : le bouton ouvre leur liste, chacun vers la Messagerie" do
    a = @project.install_tool!(kind: "campfire", name: "general", creator: @other_one)
    b = @project.install_tool!(kind: "campfire", name: "life", creator: @other_one)

    get project_path(@project, ancienne: 1)

    assert_select "[data-testid='project-chat-open']", 0
    assert_select "[data-testid='project-chat-menu-trigger']"
    assert_select "a[data-testid='project-chat-salon-#{a.id}'][href='#{MessagingHub::Links.room(a.root_recording)}']", text: /general/
    assert_select "a[data-testid='project-chat-salon-#{b.id}'][href='#{MessagingHub::Links.room(b.root_recording)}']", text: /life/
  end

  test "les non-lus des salons s'affichent sur le bouton" do
    channel = @project.install_tool!(kind: "campfire", creator: @other_one)
    ProjectMembership.find_by(project: @project, user: @me).update_column(:created_at, 2.days.ago)
    2.times { channel.root_recording.recordable.lines.create!(creator: @other_one, body: "Coucou") }

    get project_path(@project, ancienne: 1)

    assert_select "[data-testid='project-chat-unread']", text: "2"
  end

  test "un projet sans chat montre « Chat désactivé · Activer »" do
    get project_path(@project, ancienne: 1)

    assert_select "[data-testid='project-chat'][data-state='off']", text: /Chat désactivé/
  end

  test "activer un projet sans salon crée « Général », abonné aux membres" do
    assert_difference -> { @project.tools.where(kind: "campfire").count }, 1 do
      patch project_chat_path(@project), params: { enabled: true }
    end

    assert_redirected_to project_path(@project)
    channel = @project.tools.find_by(kind: "campfire")
    assert channel.enabled
    assert_equal "Général", channel.root_recording.title
    assert @project.reload.chat_enabled?
  end

  test "désactiver éteint tous les salons, réactiver les rallume sans en créer" do
    a = @project.install_tool!(kind: "campfire", creator: @other_one)
    b = @project.install_tool!(kind: "campfire", name: "life", creator: @other_one)

    patch project_chat_path(@project), params: { enabled: false }
    assert_not a.reload.enabled
    assert_not b.reload.enabled
    assert_not @project.reload.chat_enabled?
    # La Messagerie ne les compte plus.
    assert_empty Campfire.ids_for_member(@me, @hub)

    assert_no_difference -> { @project.tools.where(kind: "campfire").count } do
      patch project_chat_path(@project), params: { enabled: true }
    end
    assert a.reload.enabled
    assert b.reload.enabled
  end

  test "ajouter un salon depuis le bouton ouvre ce salon dans la Messagerie" do
    @project.install_tool!(kind: "campfire", creator: @other_one)

    assert_difference -> { @project.tools.where(kind: "campfire").count }, 1 do
      post salons_project_chat_path(@project), params: { name: "compta" }
    end

    new = @project.tools.where(kind: "campfire").order(:id).last
    assert_equal "compta", new.root_recording.title
    assert_redirected_to MessagingHub::Links.room(new.root_recording)
  end

  test "un non-membre du projet ne peut ni activer ni ajouter de salon" do
    @project.project_memberships.find_by(user: @me).destroy!
    # Un admin du hub garde le geste, comme partout ailleurs : on teste un membre.
    Membership.find_by(user: @me, hub: @hub).update_column(:role, "member")

    patch project_chat_path(@project), params: { enabled: true }
    assert_response :forbidden
    post salons_project_chat_path(@project), params: { name: "x" }
    assert_response :forbidden
    assert_not @project.tools.exists?(kind: "campfire")
  end

  test "« Ajouter un outil » ne propose plus le Chat, et un POST forgé est refusé" do
    @project.install_tool!(kind: "message_board", creator: @other_one)

    get project_path(@project, ancienne: 1)
    assert_select "[data-testid='add-tool-modal'] select option[value='campfire']", 0

    post project_tools_path(@project), params: { kind: "campfire" }
    assert_not @project.tools.exists?(kind: "campfire")
  end

  test "un projet neuf naît sans chat, et le picker ne le propose plus" do
    get "/api/v1/my/projects/new", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    form = JSON.parse(response.body)["new_project"]
    kinds = form["tools"].map { _1["kind"] }
    assert_not_includes kinds, "campfire"
    assert_not_includes form["always_tools"], "campfire"

    post projects_path, params: { project: { name: "Neuf", kind: "circle" }, tools: %w[message_board campfire] }
    new = Project.find_by!(name: "Neuf")
    assert new.tools.exists?(kind: "message_board")
    assert_not new.tools.exists?(kind: "campfire")
  end

  test "le Chat n'a plus de ligne dans « Outils de la page » du ···" do
    channel = @project.install_tool!(kind: "campfire", creator: @other_one)

    get project_path(@project, ancienne: 1)
    assert_select "[data-testid='tool-toggle-#{channel.id}']", 0
  end

  test "un hub qui a éteint le Chat n'affiche pas de bouton" do
    @project.install_tool!(kind: "campfire", creator: @other_one)
    @hub.update!(disabled_tools: [ "campfire" ])

    get project_path(@project, ancienne: 1)
    assert_select "[data-testid='project-chat']", 0
  end
end
