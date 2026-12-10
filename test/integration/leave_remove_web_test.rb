require "test_helper"

# Issue #30 — Quitter un projet / retirer une personne d'un hub
# (Basecamp 5 articles 1184 "Leaving project/account" + 1093 "Removing people").
#
# Three flows, all confirmed in the UI, none cascading into recordings:
#   1. Self-leave a PROJECT (member removes their own ProjectMembership).
#   2. Self-leave a HUB     (member removes their own Membership).
#   3. Admin removes a person from the HUB (deletes their Membership + the
#      hub's ProjectMemberships), preserving the global User and all content.
#
# Hard guard: the LAST admin of a hub can neither leave nor be removed —
# enforced at the model level (Membership before_destroy), so the API spine
# can't bypass it either.
class LeaveRemoveWebTest < ActionDispatch::IntegrationTest
  setup do
    @hub    = hubs(:wallonie)
    @admin  = users(:one)  # only admin of Wallonie
    @member = users(:two)  # plain member of Wallonie
  end

  # --- 1. Self-leave a project ------------------------------------------------

  test "a member leaves a project and loses access while their content stays" do
    sign_in_as @member
    post switch_hub_path(@hub)

    project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @admin)
    # #814 — le créateur est AUSSI membre, comme le fait toujours
    # `ProjectsController#create`. Sans lui, la fixture montait un état que
    # l'application ne produit jamais (un projet dont le créateur n'est pas
    # membre), et `@member` s'y trouvait seul — donc retenu par la garde
    # « il reste quelqu'un d'autre ». Le flux décrit par ce test est intact.
    project.project_memberships.create!(user: @admin)
    project.project_memberships.create!(user: @member)
    board = project.install_tool!(kind: "message_board", name: "Annonces", creator: @admin).root_recording
    note  = Recording.compose!(bucket: project, creator: @member, parent: board,
                               recordable: Message.new, title: "Mon message")

    assert_difference -> { project.project_memberships.where(user: @member).count }, -1 do
      delete project_project_membership_path(project, @member)
    end

    # Content authored by the leaver is preserved.
    assert Recording.exists?(note.id), "the leaver's recording must survive"
    assert_equal @member.id, note.reload.creator_id

    # #1170 — ce qui est PERDU, c'est l'écriture. Depuis le 2026-09-09 la page se
    # lit encore (« pas de projet secret »), en lecture seule et sans un geste.
    project.update!(access: "invite_only")
    get project_path(project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=project-readonly-banner]", 1
    assert_not project.writable_by?(@member)
  end

  test "a member cannot remove another person from a project" do
    sign_in_as @member
    post switch_hub_path(@hub)

    project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", access: "all_access", creator: @admin)
    project.project_memberships.create!(user: @member)
    project.project_memberships.create!(user: @admin)

    assert_no_difference -> { project.project_memberships.where(user: @admin).count } do
      delete project_project_membership_path(project, @admin)
    end
    assert_response :redirect
  end

  test "an admin can remove another person from a project" do
    sign_in_as @admin
    post switch_hub_path(@hub)

    project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", access: "all_access", creator: @admin)
    project.project_memberships.create!(user: @admin) # #814 — cf. plus haut : le créateur est membre
    project.project_memberships.create!(user: @member)

    assert_difference -> { project.project_memberships.where(user: @member).count }, -1 do
      delete project_project_membership_path(project, @member)
    end
  end

  # --- 2. Self-leave a hub ----------------------------------------------------

  test "a member can leave a hub, dropping their membership and project memberships" do
    sign_in_as @member
    post switch_hub_path(@hub)

    project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @admin)
    pm = project.project_memberships.create!(user: @member)
    note = Recording.compose!(bucket: project, creator: @member,
                              recordable: Message.new, title: "Mon message")

    assert_difference -> { Membership.where(user: @member, hub: @hub).count }, -1 do
      delete membership_path
    end

    assert_not ProjectMembership.exists?(pm.id), "hub project memberships are dropped"
    assert User.exists?(@member.id), "the global user is preserved"
    assert Recording.exists?(note.id), "the leaver's content is preserved"
  end

  test "the last admin of a hub cannot leave it" do
    sign_in_as @admin
    post switch_hub_path(@hub)

    assert_no_difference -> { Membership.where(user: @admin, hub: @hub).count } do
      delete membership_path
    end
  end

  # --- 3. Admin removes a person from the hub ---------------------------------

  test "an admin removes a person from the hub, keeping the user and content" do
    sign_in_as @admin
    post switch_hub_path(@hub)

    project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @admin)
    pm = project.project_memberships.create!(user: @member)
    note = Recording.compose!(bucket: project, creator: @member,
                              recordable: Message.new, title: "Mon message")
    membership = memberships(:two_wallonie)

    assert_difference -> { Membership.where(user: @member, hub: @hub).count }, -1 do
      delete hub_settings_person_path(membership)
    end

    assert_not ProjectMembership.exists?(pm.id), "hub project memberships are dropped"
    assert User.exists?(@member.id), "the global user is preserved"
    assert Recording.exists?(note.id), "the removed person's content is preserved"
    assert_equal @member.id, note.reload.creator_id
  end

  test "an admin cannot remove the last admin of the hub" do
    sign_in_as @admin
    post switch_hub_path(@hub)

    membership = memberships(:one_wallonie)
    assert_no_difference -> { Membership.where(user: @admin, hub: @hub).count } do
      delete hub_settings_person_path(membership)
    end
  end

  test "a non-admin cannot remove a person from the hub" do
    sign_in_as @member
    post switch_hub_path(@hub)

    membership = memberships(:one_wallonie)
    assert_no_difference -> { Membership.where(hub: @hub).count } do
      delete hub_settings_person_path(membership)
    end
    assert_response :redirect # bounced by require_admin
  end

  # --- Hub isolation ----------------------------------------------------------

  test "an admin cannot remove a membership belonging to another hub" do
    sign_in_as @admin
    post switch_hub_path(@hub) # active hub = Wallonie

    other = memberships(:one_catalunya) # membership in a different hub
    assert_no_difference -> { Membership.where(hub: hubs(:catalunya)).count } do
      delete hub_settings_person_path(other)
    end
  end
end
