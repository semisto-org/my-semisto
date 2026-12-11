require "test_helper"

# 1176 §6.2 — « Rename & Settings » : chez Basecamp le nom et la description d'un
# projet se modifient à tout moment. Notre menu ··· portait déjà tout le reste du
# panneau (dossier, pôle, image, accès, pointage) mais PAS le nom — alors que
# `PATCH /projects/:id` l'acceptait depuis toujours. Il ne manquait que la porte.
class ProjectRenameTest < ActionDispatch::IntegrationTest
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

  test "le menu du projet mène à l'écran « Réglages du projet »" do
    get project_path(@project, ancienne: 1)
    assert_response :success
    lien = css_select("[data-testid=project-rename]").sole
    assert_equal edit_project_path(@project), lien["href"]
    assert_equal I18n.t("ui.reglages_du_projet"), lien.text.squish
    # Le glyphe est un vrai crayon, pas le `external_link` sur lequel `nav_icon`
    # retombe EN SILENCE quand la clé lui manque — le défaut que ce test attrape.
    assert_equal 1, lien.css("svg").size
    # Nokogiri normalise les balises auto-fermantes : on compare les tracés, pas
    # le HTML brut. Les deux `d` du crayon, et surtout PAS celui du lien externe.
    traces = lien.css("svg path").map { |p| p["d"] }
    assert_equal 2, traces.size
    assert traces.all? { |d| ApplicationHelper::NAV_ICONS["pencil"].include?(d) },
           "le glyphe n'est pas le crayon : #{traces.inspect}"
    assert_no_match(/M14 3h7v7/, traces.join, "c'est le fallback external_link")
  end

  test "l'écran d'édition rend le nom courant et la description" do
    get edit_project_path(@project, ancienne: 1)
    assert_response :success
    assert_equal "Abbaye de Leffe", css_select("[data-testid=project-name-field]").sole["value"]
    assert_select "[data-testid=project-rename-form]"
  end

  test "les réglages d'un projet ordinaire vont à l'écran React, ceux du Builder restent à la v1" do
    get edit_project_path(@project)
    assert_redirected_to "/app/projets/#{@project.id}/reglages"

    builder = Project.create!(hub: @hub, name: "Builder", kind: "builder", creator: @user)
    get edit_project_path(builder)
    assert_no_match(%r{/app/}, response.location.to_s, "le projet du Builder n'a pas d'écran React")
  end

  test "renommer un projet change son nom, et le titre de l'écran suit" do
    patch project_path(@project), params: { project: { name: "Abbaye de Maredsous" } }
    assert_redirected_to project_path(@project)
    assert_equal "Abbaye de Maredsous", @project.reload.name

    get project_path(@project, ancienne: 1)
    assert_select "h1", text: "Abbaye de Maredsous"
  end

  test "la description se modifie au même formulaire" do
    patch project_path(@project), params: { project: { description: "<div>Le verger conservatoire.</div>" } }
    assert_equal "Abbaye de Leffe", @project.reload.name, "le nom ne bouge pas quand on ne l'envoie pas"
    assert_match(/verger conservatoire/, @project.description.to_s)
  end

  # Un nom vide est refusé par le modèle (`validates :name, presence: true`) ; le
  # contrôleur le DIT au lieu de rendre un 500 que Turbo avalerait.
  test "un nom vide est refusé, et l'ancien nom survit" do
    patch project_path(@project), params: { project: { name: "  " } }
    assert_response :redirect
    assert flash[:alert].present?, "le refus se dit"
    assert_equal "Abbaye de Leffe", @project.reload.name
  end

  # ISC-443 — la règle d'accès vaut pour TOUTES les portes du contrôleur. `update`
  # refaisait son propre `find` sans contrôle : un membre du hub non membre d'un
  # projet `invite_only` pouvait le renommer par un PATCH direct, sans jamais voir
  # l'écran. La porte d'écriture est celle qui compte le plus.
  test "un membre du hub hors du projet ne peut ni ouvrir l'écran ni renommer" do
    sign_in_as @dehors
    post switch_hub_path(@hub)

    get edit_project_path(@project, ancienne: 1)
    assert_response :not_found

    patch project_path(@project), params: { project: { name: "Détourné" } }
    assert_response :not_found
    assert_equal "Abbaye de Leffe", @project.reload.name
  end

  # ── #806 — les DATES du projet ──────────────────────────────────────────────
  # Elles existaient en base et alimentaient déjà le jalon « Fin du projet » du
  # calendrier, mais n'étaient éditables nulle part : le jalon ne pouvait ni
  # naître, ni bouger, ni disparaître.
  test "l'écran d'édition rend les dates de début et de fin" do
    @project.update!(starts_on: Date.new(2026, 3, 1), ends_on: Date.new(2026, 11, 30))

    get edit_project_path(@project, ancienne: 1)
    assert_response :success
    assert_equal "2026-03-01", css_select("[data-testid=project-starts-on-field]").sole["value"]
    assert_equal "2026-11-30", css_select("[data-testid=project-ends-on-field]").sole["value"]
  end

  test "dater un projet persiste les deux bornes" do
    patch project_path(@project), params: { project: { starts_on: "2026-03-01", ends_on: "2026-11-30" } }
    assert_redirected_to project_path(@project)

    @project.reload
    assert_equal Date.new(2026, 3, 1), @project.starts_on
    assert_equal Date.new(2026, 11, 30), @project.ends_on
  end

  test "vider les dates les efface" do
    @project.update!(starts_on: Date.new(2026, 3, 1), ends_on: Date.new(2026, 11, 30))

    patch project_path(@project), params: { project: { starts_on: "", ends_on: "" } }

    @project.reload
    assert_nil @project.starts_on, "un champ vidé efface la date"
    assert_nil @project.ends_on
  end

  # ── #806 — le renommage laisse une TRACE ────────────────────────────────────
  test "renommer écrit un événement d'activité qui nomme l'ancien et le nouveau" do
    assert_difference -> { Event.where(action: "project_renamed").count }, 1 do
      patch project_path(@project), params: { project: { name: "Abbaye de Maredsous" } }
    end

    event = Event.where(action: "project_renamed").last
    assert_equal @project, event.bucket
    assert_equal @project, event.target
    assert_equal @user, event.actor
    assert_equal "Abbaye de Leffe", event.details["from"]
    assert_equal "Abbaye de Maredsous", event.details["to"]
  end

  test "sauver sans changer le nom n'écrit aucun événement de renommage" do
    assert_no_difference -> { Event.where(action: "project_renamed").count } do
      patch project_path(@project), params: { project: { description: "<div>Inchangé côté nom.</div>" } }
      patch project_path(@project), params: { project: { name: "Abbaye de Leffe" } }
    end
  end

  test "le fil d'activité rend le renommage en français, avec le nom du projet" do
    patch project_path(@project), params: { project: { name: "Abbaye de Maredsous" } }

    get activity_feed_path
    assert_response :success
    assert_match "a renommé le projet", response.body
    assert_match "Abbaye de Maredsous", response.body
  end

  # Le QG est un singleton verrouillé sur son `kind` et son `access` (#731), pas
  # sur son NOM : un hub doit pouvoir appeler son quartier général comme il veut.
  test "le QG du hub se renomme comme les autres" do
    qg = @hub.ensure_hq!(@user)
    patch project_path(qg), params: { project: { name: "La Grange" } }
    assert_equal "La Grange", qg.reload.name
    assert_equal "hq", qg.kind, "renommer ne dégrade pas le QG en projet ordinaire"
  end
  test "la veille de Nova s'active dans les réglages du projet" do
    get edit_project_path(@project, ancienne: 1)
    assert_select "[data-testid=project-nova-watch-field]"
    patch project_path(@project), params: { project: { name: @project.name, nova_watch: "1" } }
    assert @project.reload.nova_watch
    patch project_path(@project), params: { project: { name: @project.name, nova_watch: "0" } }
    refute @project.reload.nova_watch
  end
end
