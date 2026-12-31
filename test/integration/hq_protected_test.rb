require "test_helper"

# #904 — le QG (`Project#kind == "hq"`) est le projet SINGLETON du hub : l'Agenda
# du hub et le fil du hub y vivent, et l'index unique partiel
# `index_projects_single_hq_per_hub` interdit d'en faire naître un second (#731).
#
# Le menu ••• des réglages le traitait pourtant comme un projet ordinaire. Trois
# gestes lui étaient offerts, aucun gardé : « Enregistrer comme modèle » rendait
# une 500 en un clic (on demandait un second `kind: "hq"`), « Mettre à la
# corbeille » RÉUSSISSAIT — le hub perdait son Agenda et son fil — et « Archiver »
# avait exactement le même trou.
#
# On vise les VRAIES routes : un 404 de route inexistante imiterait un refus.
class HqProtectedTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    Membership.find_or_create_by!(user: @user, hub: @hub) { |m| m.role = "admin" }
              .update!(role: "admin")
    @qg = @hub.ensure_hq!(@user)
    @ordinaire = Project.create!(hub: @hub, name: "Verger conservatoire", kind: "circle",
                                 access: "all_access", creator: @user)
    @ordinaire.project_memberships.find_or_create_by!(user: @user)
  end

  def etat(project) = project.reload.slice(:status, :trashed_at)

  # ── Côté serveur : refusé, et sans trace ────────────────────────────────
  test "« Enregistrer comme modèle » sur le QG est refusé, pas une 500" do
    before = Project.count

    post save_as_template_project_path(@qg)

    assert_response :redirect
    assert_equal I18n.t("flash.projects.hq_protected"), flash[:alert]
    assert_equal before, Project.count, "aucun projet n'est né de ce clic"
  end

  test "mettre le QG à la corbeille est refusé côté serveur" do
    patch move_to_trash_project_path(@qg)

    assert_response :redirect
    assert_equal I18n.t("flash.projects.hq_protected"), flash[:alert]
    assert_equal({ "status" => "active", "trashed_at" => nil }, etat(@qg))
  end

  test "archiver le QG par PATCH est refusé côté serveur" do
    patch project_path(@qg), params: { project: { status: "archived" } }

    assert_response :redirect
    assert_equal "active", @qg.reload.status
  end

  # ── Non-régression : un projet ordinaire garde ses trois gestes ─────────
  test "un projet ordinaire s'archive, se jette et se copie toujours" do
    post save_as_template_project_path(@ordinaire)
    assert_nil flash[:alert], flash[:alert].to_s

    patch project_path(@ordinaire), params: { project: { status: "archived" } }
    assert_equal "archived", @ordinaire.reload.status

    @ordinaire.update!(status: "active")
    patch move_to_trash_project_path(@ordinaire)
    assert_equal "trashed", @ordinaire.reload.status
  end

  # ── Le menu ne les propose plus ─────────────────────────────────────────
  test "le menu ••• du QG n'offre ni modèle, ni archivage, ni corbeille" do
    get project_path(@qg, ancienne: 1)
    assert_response :success

    assert_select "[data-testid='project-save-as-template']", false
    assert_select "[data-testid='project-archive']", false
    assert_select "[data-testid='project-trash']", false
  end

  test "le menu ••• d'un projet ordinaire les offre toujours" do
    get project_path(@ordinaire, ancienne: 1)

    assert_select "[data-testid='project-save-as-template']", { minimum: 1 }
    assert_select "[data-testid='project-archive']", { minimum: 1 }
    assert_select "[data-testid='project-trash']", { minimum: 1 }
  end
end
