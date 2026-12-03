require "application_system_test_case"

# 7b.4-V1 T5 (ISC-505/509) — le cycle de vie au navigateur : geste de passage
# avec note depuis la page de l'outil « Conception », historique visible, filtre
# de la lentille.
class ConceptioLifecycleSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "conceptio", hub: @hub)
    @design = Project.create!(hub: @hub, name: "Jardin-forêt système", kind: "design", creator: @user)
    @design.project_memberships.create!(user: @user)
  end

  # Epic #1014 — le geste se fait désormais depuis la page de l'outil
  # « Conception » du projet, dans le shell Projecto : le designer ne change plus
  # de shell entre son équipe et sa conception.
  test "moving a design to another phase from the project's Conception tool, note included" do
    sign_in_as @user
    visit conception_tool_path(@design, creator: @user)

    assert_selector "[data-testid=design-phase-badge]", text: "Réception"
    find("[data-testid=phase-select]").find("option", text: "Design détaillé").select_option
    # Saisie via les helpers du banc — la frappe Selenium directe se perd
    # par instabilité connue (même parade que le login).
    js_fill "phase_transition[note]", "Devis signé hier"
    js_submit "[data-testid=phase-submit]"

    assert_selector "[data-testid=design-phase-badge]", text: "Design détaillé"
    assert_selector "[data-testid=phase-history]", text: "Réception → Design détaillé"
    assert_selector "[data-testid=phase-history]", text: "Devis signé hier"
    assert_equal "detailed_design", @design.reload.design_phase
  end

  test "reader mode wears the banner and blocks tools with an explicit toast (ISC-503)" do
    @design.install_tool!(kind: "plan", name: "Plan", creator: @user)
    sign_in_as @user
    visit project_conception_editor_path(@design)

    find("[data-testid=role-switch] summary").click
    find("[data-testid=role-reader]").click
    assert_selector "[data-testid=reader-banner]", text: "Mode lecteur : consultation seule."

    # L'outil de tracé répond par le toast explicite, sans s'activer.
    find("[data-testid=tool-patch]").click
    assert_selector "[data-testid=reader-toast]", text: "Mode lecteur : cet outil est en consultation seule."

    find("[data-testid=role-switch] summary").click
    find("[data-testid=role-editor]").click
    assert_no_selector "[data-testid=reader-banner]"
  end

  test "the lens filter narrows the list by phase" do
    # #984 — l'écran « Projets » ne liste que les designs SORTIS du triage
    # (pré-design → terminé) ; Réception/Offre vivent sur « Demandes ».
    @design.update!(design_phase: "pre_design")
    Project.create!(hub: @hub, name: "Autre design", kind: "design", creator: @user, design_phase: "detailed_design")
    sign_in_as @user
    visit conceptio_designs_path

    assert_selector "[data-testid=design-row]", count: 2
    # `js_click` plutôt qu'un clic Selenium : sous charge, un clic synthétique se
    # perd par intermittence (parade du dépôt, `application_system_test_case`),
    # et le banc annonçait alors « 2 lignes au lieu d'1 » — un filtre cassé, là
    # où c'est le clic qui n'était jamais arrivé. Le garde d'`js_click` continue
    # de prouver que la puce est bien celle qui reçoit le clic à cet endroit.
    js_click("[data-testid=phase-chip-detailed_design]")
    assert_selector "[data-testid=design-row]", count: 1
    assert_selector "[data-testid=design-row-link]", text: "Autre design"
    assert_selector "[data-testid=phase-chip-all]", text: /2/ # le retour reste offert
  end
end
