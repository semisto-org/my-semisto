require "test_helper"

# #744 — rendre le mode d'accès LISIBLE. Remarque Michael du 2026-08-19, en
# diagnostiquant le picker @mention : « je crois que c'était un projet accessible
# à tout le hub — d'ailleurs ce n'est pas clair, dans le menu du projet ».
#
# `Project::ACCESSES` pilote des comportements réels — visibilité, pièce des
# @mentions, activité — et AUCUNE surface ne le disait en clair.
class ProjectAccessVisibilityTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @dehors = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    Membership.find_or_create_by!(user: @dehors, hub: @hub) { |m| m.role = "member" }
    @project = Project.create!(hub: @hub, name: "Abbaye de Leffe", kind: "circle",
                               creator: @user, access: "invite_only")
    @project.project_memberships.find_or_create_by!(user: @user)
  end

  # ── La phrase déclarative ──────────────────────────────────────────────
  test "la page « Qui participe » ouvre sur la phrase du mode, dans les deux sens" do
    get project_people_path(@project)
    assert_response :success
    phrase = css_select("[data-testid=access-sentence]").sole.text.squish
    assert_match(/Ce projet est sur invitation\./, phrase)
    assert_match(/Seules les personnes ci-dessous y ont accès\./, phrase)
    # Le MODE est en gras : c'est le seul mot qu'on vient chercher là.
    assert_equal I18n.t("ui.pp_access_mode_invite_only"),
                 css_select("[data-testid=access-sentence] strong").sole.text

    @project.update!(access: "all_access")
    get project_people_path(@project)
    phrase = css_select("[data-testid=access-sentence]").sole.text.squish
    assert_match(/Ce projet est accessible à tout le hub\./, phrase)
    assert_match(/Tous les membres du hub y ont accès\./, phrase)
  end

  # ── La bascule ─────────────────────────────────────────────────────────
  test "la bascule change le mode en un geste, dans les deux sens" do
    patch project_path(@project), params: { project: { access: "all_access" } }
    assert_equal "all_access", @project.reload.access
    patch project_path(@project), params: { project: { access: "invite_only" } }
    assert_equal "invite_only", @project.reload.access
  end

  test "la bascule est ABSENTE pour qui ne peut pas gérer le projet" do
    # Un membre du hub, membre du projet, mais ni admin de hub ni admin du projet.
    Membership.find_by(user: @user, hub: @hub).update_column(:role, "member")
    autre = User.create!(email_address: "simple@example.com", password: "password", full_name: "Simple")
    Membership.create!(user: autre, hub: @hub, role: "member")
    @project.project_memberships.find_or_create_by!(user: autre)
    sign_in_as autre
    post switch_hub_path(@hub)
    get project_people_path(@project)
    assert_response :success
    assert_select "[data-testid=access-sentence]"       # la phrase, oui
    assert_select "[data-testid=toggle-access]", 0      # le geste, non
  end

  # ── L'effet RÉEL de la bascule ─────────────────────────────────────────
  #
  # #1170 (2026-09-11) — LA BASCULE NE GOUVERNE PLUS LA VISIBILITÉ, ELLE GOUVERNE
  # L'ÉCRITURE. Décision Michael du 2026-09-09 : « il n'y aurait pas de projet
  # secret dans Terranova ». La page s'ouvre dans les deux états ; ce qui change,
  # c'est qu'en `invite_only` un non-membre la lit SANS pouvoir y écrire, bandeau
  # à l'appui. C'est cette différence-là que le banc mesure maintenant.
  test "basculer ouvre et referme l'ÉCRITURE pour un membre du hub hors projet" do
    sign_in_as @dehors
    post switch_hub_path(@hub)
    get project_path(@project)
    assert_response :success
    assert_select "[data-testid=project-readonly-banner]", 1
    assert_not @project.writable_by?(@dehors)

    @project.update!(access: "all_access")
    get project_path(@project)
    assert_response :success
    assert_select "[data-testid=project-readonly-banner]", 0
    assert @project.reload.writable_by?(@dehors)

    @project.update!(access: "invite_only")
    get project_path(@project)
    assert_response :success
    assert_select "[data-testid=project-readonly-banner]", 1
    assert_not @project.reload.writable_by?(@dehors)
  end

  # ── L'exception QG (#731) ──────────────────────────────────────────────
  test "le QG n'a pas de bascule, et son PATCH access est sans effet" do
    qg = @hub.ensure_hq!(@user)
    assert_predicate qg, :hq?
    get project_people_path(qg)
    assert_response :success
    assert_select "[data-testid=access-sentence]"
    assert_select "[data-testid=access-hq-note]"
    assert_select "[data-testid=toggle-access]", 0

    # L'invariant est au MODÈLE : aucune porte ne peut le contourner.
    patch project_path(qg), params: { project: { access: "invite_only" } }
    assert_equal "all_access", qg.reload.access
    qg.update!(access: "invite_only")
    assert_equal "all_access", qg.reload.access
  end

  # ── Le libellé court du header ─────────────────────────────────────────
  #
  # ISC-905 (#1031, demande Michael 2026-09-02) — SUR LA PAGE DU PROJET, LE
  # BADGE N'EST PLUS UN LIEN : il est le LIBELLÉ d'un lien, celui qui portait
  # « avatars + Qui participe » et qui les porte maintenant tous les deux. Les
  # deux répondaient à la même question et menaient au même écran ; ils
  # fusionnent, et le survol traite l'ensemble comme un bloc.
  #
  # Ce que ce banc garde ne change pas d'un mot : le libellé dit l'accès, il
  # suit le mode, et il MÈNE à « Qui participe ». C'est le porteur du `href` qui
  # remonte d'un cran — et le banc le suit là où il est.
  #
  # Ailleurs (barre permanente d'un recording, écran d'outil ci-dessous), le
  # badge reste un lien à part entière : il n'y a pas d'avatars avec quoi
  # fusionner. Le test suivant le vérifie, inchangé.
  test "le header du PROJET porte le libellé court, cliquable vers « Qui participe »" do
    get project_path(@project)
    assert_response :success
    badge = css_select("[data-testid=pt-project-access]").sole
    assert_equal I18n.t("ui.pt_access_invite_only"), badge.text.squish
    assert_equal project_people_path(@project),
                 badge.ancestors("a").first&.[]("href"),
                 "le libellé vit DANS le lien vers « Qui participe » — un seul bloc, une seule destination"
    assert_equal "invite_only", badge["data-state"]

    @project.update!(access: "all_access")
    get project_path(@project)
    badge = css_select("[data-testid=pt-project-access]").sole
    assert_equal I18n.t("ui.pt_access_all"), badge.text.squish
    assert_equal "all_access", badge["data-state"]
  end

  test "les écrans d'OUTIL portent le même libellé — c'est le header partagé" do
    todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    get todoset_path(todoset)
    assert_response :success
    badge = css_select("[data-testid=pt-project-access]").sole
    assert_equal I18n.t("ui.pt_access_invite_only"), badge.text.squish
    assert_equal project_people_path(@project), badge["href"]
  end

  test "un écran sans projet ne qualifie rien" do
    get activity_feed_path
    assert_response :success
    assert_select "[data-testid=pt-project-access]", 0
  end
end
