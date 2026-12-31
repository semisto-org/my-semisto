require "test_helper"

class GroupsTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @member = users(:two)
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  # ISC-46 — l'admin gère les groupes dans les Paramètres du hub (#874 : l'écran
  # a quitté Adminland, qui devient l'admin multi-hubs).
  test "admin creates a group and adds a member" do
    assert_difference -> { @hub.groups.count }, 1 do
      post hub_settings_groups_path, params: { group: { name: "Cercle Design" } }
    end
    group = @hub.groups.order(:created_at).last
    assert_difference -> { group.users.count }, 1 do
      post add_members_hub_settings_group_path(group), params: { user_ids: [ @member.id ] }
    end
    # La liste est celle de l'écran React (la page v1 y redirige) : le groupe et son membre y sont.
    get "/api/v1/my/hub/settings/groups"
    assert_response :success
    the_group = JSON.parse(response.body)["hub_reglages_groupes"]["groupes"].find { |g| g["nom"] == "Cercle Design" }
    assert_equal [ @member.id ], the_group["membres"].map { |m| m["user_id"] }
  end

  # ISC-46 — mentioning a @group in a comment notifies every member.
  test "a @group mention in a comment notifies all group members" do
    project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @admin)
    board = project.install_tool!(kind: "message_board", name: "Annonces", creator: @admin)
    message = Recording.compose!(bucket: project, creator: @admin, parent: board.root_recording,
                                 recordable: Message.new, title: "Sujet")
    group = @hub.groups.create!(name: "Équipe")
    group.users << @member
    # Pièce du projet (bug 2026-08-19) : l'expansion d'un groupe est bornée aux
    # membres du projet — un groupié hors d'un invite_only n'est pas cité.
    project.project_memberships.create!(user: @member)

    assert_difference -> { Notification.where(recipient: @member, kind: "mention").count }, 1 do
      post message_comments_path(message), params: { comment: { body: "Coucou @équipe, à lire !" } }
    end
  end
end
