require "test_helper"

# #877 — deux défauts du Hill Chart, remontés par Michael le 2026-08-24.
#
# A — « la mise à jour de la position d'une liste ne fonctionne pas. À
#     l'enregistrement, le point apparaît toujours à l'ancienne position. »
#
#     CAUSE : les champs cachés `positions[...]` étaient rendus DANS le `<svg>`.
#     Le parseur HTML y est en « contenu étranger » : il place `<input>` dans
#     l'espace de noms SVG, pas HTML. Un `<input>` SVG n'est pas un contrôle de
#     formulaire — il n'est PAS soumis. Le glisser écrivait bien `input.value`,
#     mais `params[:positions]` arrivait vide. Ni le contrôleur ni le modèle
#     n'étaient en cause.
#
# B — la courbe était une arche sinusoïdale symétrique ; c'est une sigmoïde
#     adossée qu'il faut — plateau bas, sommet arrondi et large, fin qui
#     s'aplatit.
class HillChartTest < ActionDispatch::IntegrationTest
  include HillChartsHelper

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle",
                              access: "all_access", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                recordable: Todolist.new(tracked_on_hill: true, hill_position: 10),
                                title: "Semis de printemps")
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # ── A ──────────────────────────────────────────────────────────────────────

  test "les champs de position sont SOUMISSIBLES — hors du <svg>" do
    get hill_chart_composer_path(@todoset, ancienne: 1)
    body = response.body
    svg = body[/<svg\b.*?<\/svg>/m]
    assert svg, "le composeur doit rendre la colline"
    refute_match(/positions\[/, svg,
      "un <input> dans un <svg> est re-namespacé en SVG et n'est JAMAIS soumis (#877 A)")
    assert_match(/name="positions\[#{@selected_list.id}\]"/, body,
      "le champ doit exister — hors du svg, mais dans le formulaire")
  end

  test "poster une position l'écrit ET la relit au rendu suivant" do
    # Le test qui distingue « écrit en base » de « visible à l'écran » : le
    # symptôme de Michael était exactement cet écart.
    post hill_chart_updates_path(@todoset), params: { positions: { @selected_list.id.to_s => "70" } }
    assert_response :redirect

    assert_equal 70, @selected_list.recordable.reload.hill_position

    get todoset_path(@todoset, ancienne: 1)
    assert_response :success
    # #1035 (ISC-891) — le point n'est plus un `<circle cx>` du viewBox : la
    # colline est étirée (`preserveAspectRatio="none"`) et ses points sont des
    # éléments HTML posés en pourcentage, sans quoi un disque serait une ellipse.
    # L'abscisse se lit donc sur `data-position` — la même vérité, à un autre
    # attribut.
    assert_match(/data-position="70"/, response.body,
      "le point doit se rendre à la NOUVELLE abscisse, pas à l'ancienne")
  end

  test "la position déplacée est visible par un AUTRE membre du projet" do
    other = users(:two)
    Membership.find_or_create_by!(user: other, hub: @hub) { |m| m.role = "member" }
    @project.project_memberships.find_or_create_by!(user: other)

    post hill_chart_updates_path(@todoset), params: { positions: { @selected_list.id.to_s => "80" } }

    sign_in_as other
    post switch_hub_path(@hub)
    get todoset_path(@todoset, ancienne: 1)
    assert_match(/data-position="80"/, response.body, "une colline est une information d'ÉQUIPE")
  end

  test "le déplacement entre dans l'historique" do
    assert_difference "HillChartSnapshot.count", 1 do
      post hill_chart_updates_path(@todoset), params: { positions: { @selected_list.id.to_s => "45" } }
    end
    assert_equal 45, HillChartSnapshot.order(:created_at).last.position_for(@selected_list.id)
  end

  # ── B ──────────────────────────────────────────────────────────────────────

  test "la courbe est une sigmoïde adossée, pas une arche symétrique" do
    # Points de contrôle aux abscisses où les deux formes DIVERGENT. Le sommet
    # se ressemble d'une forme à l'autre et ne prouverait rien.
    height = ->(p) { (48 - hill_curve_y(p)) / 44.0 }

    assert_in_delta 0.0,  height.call(0),   0.01, "plateau bas au départ"
    assert_in_delta 1.0,  height.call(50),  0.01, "sommet"
    assert_in_delta 0.0,  height.call(100), 0.01, "et la fin retombe au sol"

    # Au QUART : une arche sinusoïdale donnerait 0.71. Une sigmoïde donne 0.50.
    assert_in_delta 0.50, height.call(25),  0.02, "au quart, la sigmoïde est BASSE"
    assert_in_delta 0.50, height.call(75),  0.02, "et symétriquement aux trois quarts"
    # Au DOUZIÈME : le plateau. Une arche donnerait 0.37.
    assert_operator height.call(12), :<, 0.25, "le départ doit être PLAT, pas raide"
  end

  test "le sommet est ARRONDI ET LARGE : il varie peu autour du milieu" do
    height = ->(p) { (48 - hill_curve_y(p)) / 44.0 }
    # Sur ±10 autour du sommet, une sigmoïde perd peu ; une arche pointue perdrait
    # nettement plus.
    assert_operator height.call(40), :>, 0.85, "le sommet s'étale"
    assert_operator height.call(60), :>, 0.85
  end

  test "les libellés sont ceux décidés, en français" do
    get todoset_path(@todoset, ancienne: 1)
    assert_match(/On se prépare/, response.body)
    assert_match(/Devient réalité/, response.body)
    refute_match(/FIGURING THINGS OUT/i, response.body, "aucun anglais Basecamp verbatim")
    refute_match(/Montée<|Descente</, response.body, "les anciens libellés décrivaient le dessin")
  end
end
