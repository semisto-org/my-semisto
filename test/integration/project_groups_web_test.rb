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
    @membre = users(:two)    # membre simple
    @projet = Project.create!(hub: @hub, name: "Forêt-jardin", kind: "circle",
                              access: "invite_only", creator: @admin)
    @projet.project_memberships.create!(user: @admin)
    @projet.project_memberships.create!(user: @membre) # membre du projet, mais pas admin du hub
    # La personne que le GROUPE apporte : membre du hub, absente du projet.
    @groupie = User.create!(email_address: "groupie@example.com", full_name: "Groupie", password: "secret123")
    @hub.memberships.create!(user: @groupie, role: "member")
    @groupe = @hub.groups.create!(name: "Cercle Design")
    @groupe.group_memberships.create!(user: @groupie)
  end

  def connecte(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  # --- La grille et ses gestes ----------------------------------------------

  test "la grille propose « Ajouter au projet » à un admin, et rien à un membre simple" do
    connecte @admin
    get project_people_path(@projet)
    assert_response :success
    assert_select "[data-testid=?]", "link-group"
    assert_select "[data-testid=?]", "unlink-group", false

    connecte @membre
    get project_people_path(@projet)
    assert_response :success
    assert_select "[data-testid=?]", "project-groups" # la grille reste LISIBLE
    assert_select "[data-testid=?]", "link-group", false
    assert_select "[data-testid=?]", "unlink-group", false
  end

  test "lier un groupe depuis l'écran fait entrer toutes ses personnes" do
    connecte @admin
    assert_difference -> { @projet.project_memberships.count }, 1 do
      post project_project_groups_path(@projet), params: { group_id: @groupe.id }
    end
    assert_redirected_to project_people_path(@projet)
    assert_includes @projet.reload.members, @groupie

    get project_people_path(@projet)
    assert_select "[data-testid=?]", "group-linked-badge"
    assert_select "[data-testid=?]", "unlink-group"
    assert_select "[data-testid=?]", "group-derived-count", /1 personne ici par ce groupe/
  end

  test "délier un groupe depuis l'écran retire les accès dérivés" do
    connecte @admin
    post project_project_groups_path(@projet), params: { group_id: @groupe.id }
    assert_difference -> { @projet.project_memberships.count }, -1 do
      delete project_project_group_path(@projet, @groupe)
    end
    assert_not @projet.reload.members.include?(@groupie)
  end

  test "délier est refusé quand il viderait le projet, et le refus dit pourquoi" do
    connecte @admin
    post project_project_groups_path(@projet), params: { group_id: @groupe.id }
    # Le groupe devient la SEULE source d'humains du projet.
    @projet.project_memberships.where(user: [ @admin, @membre ]).destroy_all

    assert_no_difference -> { ProjectGroup.count } do
      delete project_project_group_path(@projet, @groupe)
    end
    assert_match(/sans aucun membre/, flash[:alert])
  end

  test "un membre simple ne peut ni lier ni délier" do
    connecte @membre
    assert_no_difference -> { ProjectGroup.count } do
      post project_project_groups_path(@projet), params: { group_id: @groupe.id }
    end
    assert_match(/admin/, flash[:alert])
  end

  test "un groupe d'un AUTRE hub ne se lie pas (404 — la requête part du hub)" do
    etranger = hubs(:catalunya).groups.create!(name: "Cercle Barcelone")
    connecte @admin
    post project_project_groups_path(@projet), params: { group_id: etranger.id }
    assert_response :not_found
    assert_equal 0, ProjectGroup.count
  end

  # --- Les bords -------------------------------------------------------------

  test "un projet all_access n'offre pas la liaison et le dit en une phrase" do
    @projet.update!(access: "all_access")
    connecte @admin
    get project_people_path(@projet)
    assert_select "[data-testid=?]", "link-group", false
    assert_select "[data-testid=?]", "project-groups-intro", /ouvert à tout le hub/
  end

  test "les liaisons survivent à une bascule d'accès dans les deux sens" do
    connecte @admin
    post project_project_groups_path(@projet), params: { group_id: @groupe.id }
    acces_avant = @projet.reload.member_ids.sort

    @projet.update!(access: "all_access")
    @projet.update!(access: "invite_only")

    assert_equal 1, @projet.project_groups.count
    assert_equal acces_avant, @projet.reload.member_ids.sort
    assert_not @projet.project_memberships.find_by(user: @groupie).direct
  end

  test "le dépliant « Ou choisir dans un groupe » a disparu de la boîte d'invitation" do
    connecte @admin
    get project_people_path(@projet)
    assert_select "[data-testid=?]", "invite-people" # la boîte reste
    assert_select "[data-testid=?]", "invite-from-group", false
    assert_select "[data-testid=?]", "group-add-user", false
  end

  # --- Les e-mails (ISC-863) -------------------------------------------------

  test "lier envoie UNE invitation par nouvelle arrivée, et zéro pour un membre déjà là" do
    travel_to Date.new(2026, 9, 10) do # hors période calme (ISC-614)
      deja_la = User.create!(email_address: "dejala@example.com", full_name: "Déjà Là", password: "secret123")
      @hub.memberships.create!(user: deja_la, role: "member")
      @projet.project_memberships.create!(user: deja_la)
      @groupe.group_memberships.create!(user: deja_la)

      connecte @admin
      assert_emails 1 do # @groupie entre ; `deja_la` était déjà là
        post project_project_groups_path(@projet), params: { group_id: @groupe.id }
      end
    end
  end

  test "la période calme est respectée par l'arrivée en groupe" do
    travel_to Date.new(2026, 9, 1) do # ISC-614 — période calme
      connecte @admin
      assert_emails 0 do
        post project_project_groups_path(@projet), params: { group_id: @groupe.id }
      end
      assert_includes @projet.reload.members, @groupie, "le silence de l'e-mail n'empêche pas l'accès"
    end
  end

  # --- ISC-862 : le retrait individuel dit la vérité ------------------------

  test "l'écran nomme le groupe qui donne l'accès, au lieu d'offrir un retrait qui mentirait" do
    connecte @admin
    post project_project_groups_path(@projet), params: { group_id: @groupe.id }

    get project_people_path(@projet)
    assert_select "[data-testid=?]", "carried-by-groups"
    assert_select "[data-testid=?]", "remove-from-group"
    assert_select "[data-testid=?]", "unlink-group-from-member"
    assert_match(/Cercle Design/, response.body)
  end

  test "le retrait individuel d'une personne portée par un groupe est refusé, en nommant le groupe" do
    connecte @admin
    post project_project_groups_path(@projet), params: { group_id: @groupe.id }

    assert_no_difference -> { @projet.project_memberships.count } do
      delete project_project_membership_path(@projet, @groupie)
    end
    assert_match(/Cercle Design/, flash[:alert])
  end

  test "la règle vaut AUSSI pour une membership directe portée par un groupe lié" do
    @projet.project_memberships.create!(user: @groupie) # invitée en propre
    connecte @admin
    post project_project_groups_path(@projet), params: { group_id: @groupe.id }

    assert_no_difference -> { @projet.project_memberships.count } do
      delete project_project_membership_path(@projet, @groupie)
    end
    assert_match(/Cercle Design/, flash[:alert])
  end

  # #1021 — le garde du dernier humain vaut aux TROIS portes. Ici, celle des
  # Paramètres du hub, appelée depuis l'écran projet.
  test "sortir la personne du groupe est refusé quand ça viderait le projet, et le refus nomme le projet" do
    connecte @admin
    post project_project_groups_path(@projet), params: { group_id: @groupe.id }
    @projet.project_memberships.where(user: [ @admin, @membre ]).destroy_all

    assert_no_difference -> { GroupMembership.count } do
      delete remove_member_hub_settings_group_path(@groupe, user_id: @groupie.id, project_id: @projet.id)
    end
    assert_match(/dernière personne de Forêt-jardin/, flash[:alert])
    assert_includes @projet.reload.members, @groupie
  end

  test "supprimer le groupe entier est refusé de la même façon, sans « Groupe supprimé » qui mentirait" do
    connecte @admin
    post project_project_groups_path(@projet), params: { group_id: @groupe.id }
    @projet.project_memberships.where(user: [ @admin, @membre ]).destroy_all

    assert_no_difference -> { Group.count } do
      delete hub_settings_group_path(@groupe)
    end
    # (le `notice` encore en place est celui de la liaison, deux requêtes plus haut)
    assert_no_match(/supprimé/, flash[:notice].to_s)
    assert_match(/seule source de membres/, flash[:alert])
  end

  test "sortir la personne du groupe depuis l'écran projet lui ferme le projet et rend la main" do
    connecte @admin
    post project_project_groups_path(@projet), params: { group_id: @groupe.id }

    delete remove_member_hub_settings_group_path(@groupe, user_id: @groupie.id, project_id: @projet.id)
    assert_redirected_to project_people_path(@projet)
    assert_not @projet.reload.members.include?(@groupie)
  end
end
