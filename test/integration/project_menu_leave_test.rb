require "test_helper"

# #814 — le ··· d'un projet Basecamp porte « Copy Link » et « Leave this
# project ». Chez nous `shared/_copy_link_item` servait dans onze vues mais pas
# ici, et « se retirer » ne vivait que sur la page « Qui participe », où il
# fallait savoir aller le chercher.
#
# La garde du départ a aussi changé de NATURE. Elle protégeait le CRÉATEUR : il
# ne pouvait jamais quitter un projet, même après l'avoir passé à quelqu'un
# d'autre, même s'il n'y travaillait plus depuis un an. Ce qu'on veut protéger
# n'est pas une personne, c'est le fait qu'un projet ne se retrouve pas SANS
# PERSONNE.
class ProjectMenuLeaveTest < ActionDispatch::IntegrationTest
  setup do
    @creator = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @other_one, hub: @hub) { |m| m.role = "member" }

    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle",
                               creator: @creator, access: "invite_only")
    @project.project_memberships.find_or_create_by!(user: @creator)
    @project.project_memberships.find_or_create_by!(user: @other_one)

    sign_in_as @creator
    post switch_hub_path(@hub)
  end

  # ── Copier le lien ──────────────────────────────────────────────────────────
  test "le menu du projet porte « Copier le lien », vers l'URL du projet" do
    get project_path(@project, ancienne: 1)
    assert_response :success
    block = css_select("[data-testid=project-copy-link]").sole
    assert_equal project_url(@project), block.css("input[data-clipboard-target=source]").sole["value"]
    assert_equal I18n.t("ui.copy_link"), block.css("[data-clipboard-target=label]").sole.text.squish
  end

  # ── Quitter ─────────────────────────────────────────────────────────────────
  test "le menu porte « Quitter ce projet », avec sa confirmation" do
    get project_path(@project, ancienne: 1)
    assert_response :success
    button = css_select("[data-testid=project-leave]").sole
    form = button.ancestors("form").first
    assert_equal project_project_membership_path(@project, @creator), form["action"]
    assert form["data-turbo-confirm"].present?
  end

  # Vu depuis un MEMBRE ORDINAIRE, et c'est le seul point de vue où le critère se
  # vérifie : un admin du hub voit tous les projets, membre ou pas — c'est la
  # règle d'accès du hub (ISC-443), et quitter un projet ne la suspend pas.
  test "quitter un projet invite_only le fait disparaître pour de bon" do
    sign_in_as @other_one
    post switch_hub_path(@hub)

    get project_path(@project, ancienne: 1)
    assert_response :success, "membre, il y entre"

    assert_difference -> { @project.project_memberships.count }, -1 do
      delete project_project_membership_path(@project, @other_one)
    end
    assert_redirected_to root_path
    assert_not_includes @project.reload.members, @other_one

    # #1170 — quitter un projet, c'est perdre l'ÉCRITURE, plus la lecture : depuis
    # le 2026-09-09 il n'y a pas de projet secret. Ce qui reste vrai, et ce que ce
    # banc garde désormais : la page n'offre plus aucun geste, et l'ACCUEIL ne le
    # montre plus (ISC-1074 — « l'utilisateur ne doit pas être perdu avec les
    # autres projets »).
    get project_path(@project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=project-readonly-banner]", 1
    assert_not @project.writable_by?(@other_one), "quitter, c'est perdre l'écriture"

    get root_path(ancienne: 1)
    assert_response :success
    assert_no_match "Verger nord", response.body
  end

  # LE changement de garde : le créateur peut partir dès que quelqu'un reste.
  # C0 (#122) : ce quelqu'un doit être « Admin du projet » ; sinon le départ est
  # refusé, pour que le projet garde un admin humain.
  test "le CRÉATEUR peut quitter son projet s'il reste quelqu'un d'autre" do
    assert_no_difference -> { @project.project_memberships.count } do
      delete project_project_membership_path(@project, @creator)
    end
    assert_equal I18n.t("flash.project_memberships.last_admin"), flash[:alert]

    @project.project_memberships.find_by(user: @other_one).update!(role: "admin")
    delete project_project_membership_path(@project, @creator)
    assert_not_includes @project.reload.members, @creator
    assert_equal @creator, @project.creator, "il reste le créateur au sens de la trace, pas de l'accès"
    assert_includes @project.members, @other_one
  end

  test "la dernière personne ne peut pas partir, et on lui dit pourquoi" do
    @project.project_memberships.find_by(user: @other_one).destroy!

    assert_no_difference -> { @project.project_memberships.count } do
      delete project_project_membership_path(@project, @creator)
    end
    assert_redirected_to project_path(@project)
    assert_equal I18n.t("flash.project_memberships.last_member"), flash[:alert]
  end

  # Nova est membre de CHAQUE projet : la compter ferait dire « il reste
  # quelqu'un » d'un projet que le dernier humain vient de quitter.
  test "Nova ne compte pas comme « quelqu'un d'autre »" do
    @project.project_memberships.find_by(user: @other_one).destroy!
    assert_includes @project.reload.members, User.nova, "Nova est bien là"

    assert @project.last_human_member?(@creator)
    delete project_project_membership_path(@project, @creator)
    assert_includes @project.reload.members, @creator
  end

  test "le menu n'offre pas le départ à la dernière personne" do
    @project.project_memberships.find_by(user: @other_one).destroy!

    get project_path(@project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=project-leave]", 0
    assert_select "[data-testid=project-copy-link]", 1, "le lien se copie toujours"
  end

  test "un admin du hub non-membre n'a rien à quitter" do
    @project.project_memberships.find_by(user: @creator).destroy!

    get project_path(@project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=project-leave]", 0
  end

  # Un admin retirant QUELQU'UN D'AUTRE passe par la même garde : elle protège le
  # projet, pas la personne qui clique.
  test "un admin ne peut pas retirer la dernière personne d'un projet" do
    @project.project_memberships.find_by(user: @creator).destroy!
    Membership.find_by(user: @creator, hub: @hub).update!(role: "admin")

    assert_no_difference -> { @project.project_memberships.count } do
      delete project_project_membership_path(@project, @other_one)
    end
    assert_equal I18n.t("flash.project_memberships.last_member"), flash[:alert]
  end
end
