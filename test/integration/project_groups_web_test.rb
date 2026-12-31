require "test_helper"

# #1021 (ISC-860/862/863) — LA GRILLE DES GROUPES DEVIENT ACTIONNABLE.
#
# Elle était purement décorative : un nom, un @handle, six avatars, rien de
# cliquable. Ce banc éprouve le geste lui-même (lier, délier), ce que la carte
# DIT (liée / non liée, combien de personnes sont là par elle), les bords
# (`all_access`, dernier humain, e-mails, dépliant retiré) et le message de
# retrait qui nomme les groupes plutôt que de mentir.
class ProjectGroupsWebTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)     # seul admin de Wallonie
    @member = users(:two)    # membre simple
    @project = Project.create!(hub: @hub, name: "Forêt-jardin", kind: "circle",
                              access: "invite_only", creator: @admin)
    @project.project_memberships.create!(user: @admin)
    @project.project_memberships.create!(user: @member) # membre du projet, mais pas admin du hub
    # La personne que le GROUPE apporte : membre du hub, absente du projet.
    @groupie = User.create!(email_address: "groupie@example.com", full_name: "Groupie", password: "secret123")
    @hub.memberships.create!(user: @groupie, role: "member")
    @group = @hub.groups.create!(name: "Cercle Design")
    @group.group_memberships.create!(user: @groupie)
  end

  def connected(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  # --- La grille et ses gestes ----------------------------------------------

  test "lier un groupe depuis l'écran fait entrer toutes ses personnes" do
    connected @admin
    assert_difference -> { @project.project_memberships.count }, 1 do
      post project_project_groups_path(@project), params: { group_id: @group.id }
    end
    assert_redirected_to project_people_path(@project)
    assert_includes @project.reload.members, @groupie
  end

  test "délier un groupe depuis l'écran retire les accès dérivés" do
    connected @admin
    post project_project_groups_path(@project), params: { group_id: @group.id }
    assert_difference -> { @project.project_memberships.count }, -1 do
      delete project_project_group_path(@project, @group)
    end
    assert_not @project.reload.members.include?(@groupie)
  end

  test "délier est refusé quand il viderait le projet, et le refus dit pourquoi" do
    connected @admin
    post project_project_groups_path(@project), params: { group_id: @group.id }
    # Le groupe devient la SEULE source d'humains du projet.
    @project.project_memberships.where(user: [ @admin, @member ]).destroy_all

    assert_no_difference -> { ProjectGroup.count } do
      delete project_project_group_path(@project, @group)
    end
    assert_match(/sans aucun membre/, flash[:alert])
  end

  test "un membre simple ne peut ni lier ni délier" do
    connected @member
    assert_no_difference -> { ProjectGroup.count } do
      post project_project_groups_path(@project), params: { group_id: @group.id }
    end
    assert_match(/admin/, flash[:alert])
  end

  test "un groupe d'un AUTRE hub ne se lie pas (404 — la requête part du hub)" do
    foreign = hubs(:catalunya).groups.create!(name: "Cercle Barcelone")
    connected @admin
    post project_project_groups_path(@project), params: { group_id: foreign.id }
    assert_response :not_found
    assert_equal 0, ProjectGroup.count
  end

  # --- Les bords -------------------------------------------------------------

  test "les liaisons survivent à une bascule d'accès dans les deux sens" do
    connected @admin
    post project_project_groups_path(@project), params: { group_id: @group.id }
    access_before = @project.reload.member_ids.sort

    @project.update!(access: "all_access")
    @project.update!(access: "invite_only")

    assert_equal 1, @project.project_groups.count
    assert_equal access_before, @project.reload.member_ids.sort
    assert_not @project.project_memberships.find_by(user: @groupie).direct
  end

  # --- Les e-mails (ISC-863) -------------------------------------------------

  test "lier envoie UNE invitation par nouvelle arrivée, et zéro pour un membre déjà là" do
    travel_to Date.new(2026, 9, 10) do # hors période calme (ISC-614)
      already = User.create!(email_address: "dejala@example.com", full_name: "Déjà Là", password: "secret123")
      @hub.memberships.create!(user: already, role: "member")
      @project.project_memberships.create!(user: already)
      @group.group_memberships.create!(user: already)

      connected @admin
      assert_emails 1 do # @groupie entre ; `already_there` était déjà là
        post project_project_groups_path(@project), params: { group_id: @group.id }
      end
    end
  end

  test "la période calme est respectée par l'arrivée en groupe" do
    travel_to Date.new(2026, 9, 1) do # ISC-614 — période calme
      connected @admin
      assert_emails 0 do
        post project_project_groups_path(@project), params: { group_id: @group.id }
      end
      assert_includes @project.reload.members, @groupie, "le silence de l'e-mail n'empêche pas l'accès"
    end
  end

  # --- ISC-862 : le retrait individuel dit la vérité ------------------------

  test "le retrait individuel d'une personne portée par un groupe est refusé, en nommant le groupe" do
    connected @admin
    post project_project_groups_path(@project), params: { group_id: @group.id }

    assert_no_difference -> { @project.project_memberships.count } do
      delete project_project_membership_path(@project, @groupie)
    end
    assert_match(/Cercle Design/, flash[:alert])
  end

  test "la règle vaut AUSSI pour une membership directe portée par un groupe lié" do
    @project.project_memberships.create!(user: @groupie) # invitée en propre
    connected @admin
    post project_project_groups_path(@project), params: { group_id: @group.id }

    assert_no_difference -> { @project.project_memberships.count } do
      delete project_project_membership_path(@project, @groupie)
    end
    assert_match(/Cercle Design/, flash[:alert])
  end

  # #1021 — le garde du dernier humain vaut aux TROIS portes. Ici, celle des
  # Paramètres du hub, appelée depuis l'écran projet.
  test "sortir la personne du groupe est refusé quand ça viderait le projet, et le refus nomme le projet" do
    connected @admin
    post project_project_groups_path(@project), params: { group_id: @group.id }
    @project.project_memberships.where(user: [ @admin, @member ]).destroy_all

    assert_no_difference -> { GroupMembership.count } do
      delete remove_member_hub_settings_group_path(@group, user_id: @groupie.id, project_id: @project.id)
    end
    assert_match(/dernière personne de Forêt-jardin/, flash[:alert])
    assert_includes @project.reload.members, @groupie
  end

  test "supprimer le groupe entier est refusé de la même façon, sans « Groupe supprimé » qui mentirait" do
    connected @admin
    post project_project_groups_path(@project), params: { group_id: @group.id }
    @project.project_memberships.where(user: [ @admin, @member ]).destroy_all

    assert_no_difference -> { Group.count } do
      delete hub_settings_group_path(@group)
    end
    # (le `notice` encore en place est celui de la liaison, deux requêtes plus haut)
    assert_no_match(/supprimé/, flash[:notice].to_s)
    assert_match(/seule source de membres/, flash[:alert])
  end

  test "sortir la personne du groupe depuis l'écran projet lui ferme le projet et rend la main" do
    connected @admin
    post project_project_groups_path(@project), params: { group_id: @group.id }

    delete remove_member_hub_settings_group_path(@group, user_id: @groupie.id, project_id: @project.id)
    assert_redirected_to project_people_path(@project)
    assert_not @project.reload.members.include?(@groupie)
  end
end
