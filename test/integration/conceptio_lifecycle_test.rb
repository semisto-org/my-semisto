require "test_helper"

# 7b.4-V1 T5 (ISC-505/509) — le geste de passage de phase depuis la page de
# l'outil « Conception » (epic #1014), le filtre de la lentille, le tableau de
# bord (badge, historique, chiffres, surface) et le badge du header éditeur.
class ConceptioLifecycleTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt Dupont", kind: "design", creator: @user, access: "all_access")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "the phase gesture records history, denormalizes and applies the template" do
    template = Project.create!(hub: @hub, name: "Gabarit design", kind: "design", creator: @user, is_template: true, access: "all_access")
    todoset = template.install_tool!(kind: "todoset", creator: @user).root_recording
    liste = Recording.compose!(bucket: template, creator: @user, parent: todoset, recordable: Todolist.new, title: "Offre")
    Recording.compose!(bucket: template, creator: @user, parent: liste, recordable: Todo.new, title: "Chiffrer la palette", position: 0)

    assert_difference -> { PhaseTransition.count }, 1 do
      post project_phase_transitions_path(@design),
           params: { phase_transition: { to_phase: "offer", note: "Visite faite" } }
    end
    assert_redirected_to project_conception_path(@design)
    assert_equal "offer", @design.reload.design_phase
    transition = PhaseTransition.last
    assert_equal [ "reception", "offer", "Visite faite" ], [ transition.from_phase, transition.to_phase, transition.note ]
    assert @design.recordings.active.where(recordable_type: "Todolist", title: "Offre").exists?, "le gabarit s'applique à l'entrée de phase"

    follow_redirect! # /projects/:id/conception — la porte, qui pose la racine
    follow_redirect! # /concepts/:id — la page de l'outil « Conception »
    assert_select "[data-testid=design-phase-badge]", text: "Offre"
    assert_select "[data-testid=phase-history]", text: /Réception → Offre/
    assert_select "[data-testid=phase-history]", text: /Visite faite/
  end

  test "moving to the same phase is refused with the canonical alert" do
    assert_no_difference -> { PhaseTransition.count } do
      post project_phase_transitions_path(@design),
           params: { phase_transition: { to_phase: "reception" } }
    end
    assert_equal "Ce passage de phase est impossible.", flash[:alert]
  end

  test "le sélecteur de phase n'offre pas la phase courante, et s'ouvre sur la suivante" do
    # Le refus ci-dessus était le geste PAR DÉFAUT de l'écran : le select
    # contenait toutes les phases et s'ouvrait sur la courante. Suivre la pente de
    # la page donnait donc « Ce passage de phase est impossible ».
    get conception_tool_path(@design, creator: @user)
    assert_response :success
    assert_select "[data-testid=phase-select] option[value=reception]", { count: 0 },
      "on ne passe pas là où l'on est déjà"
    assert_select "[data-testid=phase-select] option[selected][value=offer]", { count: 1 },
      "la phase suivante est présélectionnée"

    # Depuis la dernière phase, il n'y a plus de suivante : le premier reste
    # sélectionnable, et l'écran ne propose toujours pas la courante.
    @design.update!(design_phase: Project::DESIGN_PHASES.last)
    get conception_tool_path(@design, creator: @user)
    assert_select "[data-testid=phase-select] option[value=?]", Project::DESIGN_PHASES.last, { count: 0 }
    assert_select "[data-testid=phase-select] option[selected]", { count: 1 }
  end

  # L'historique vide nommait « Réception » en dur, sous le badge de la phase
  # réelle : tout design importé du legacy (phase reprise SANS transition) se
  # lisait « Design détaillé » puis, juste dessous, « en Réception ».
  test "an empty history names the phase the design is actually in" do
    get conception_tool_path(@design, creator: @user)
    assert_select "p", text: /Aucune transition enregistrée — le design est en Réception\./

    @design.update!(design_phase: "detailed_design") # ce que fait l'import legacy
    get conception_tool_path(@design, creator: @user)
    assert_select "p", text: /Aucune transition enregistrée — le design est en Design détaillé\./
    assert_select "p", text: /en Réception/, count: 0
  end

  test "the lens filters by phase with live counters" do
    offre = Project.create!(hub: @hub, name: "Design en offre", kind: "design", creator: @user, access: "all_access")
    Recording.compose!(bucket: offre, creator: @user,
                       recordable: PhaseTransition.new(from_phase: "reception", to_phase: "offer"), title: nil)

    # Depuis la scission Demandes / Projets, Réception et Offre vivent sur
    # l'écran Demandes ; l'index Projets ne filtre que les phases de projet.
    get conceptio_designs_path
    assert_select "[data-testid=phase-chip-reception]", count: 0
    assert_select "[data-testid=phase-chip-offer]", count: 0
    assert_select "[data-testid=design-row]", count: 0
    assert_select "[data-testid=conceptio-tab-requests] span", text: "2"

    get conceptio_requests_path
    assert_select "[data-testid=request-row]", count: 2
    assert_select "[data-testid=requests-section-offer] [data-testid=request-name]", text: "Design en offre"

    chantier = Project.create!(hub: @hub, name: "Chantier en design", kind: "design", creator: @user,
                               access: "all_access", design_phase: "detailed_design")
    get conceptio_designs_path
    assert_select "[data-testid=phase-chip-all]", text: /1/
    assert_select "[data-testid=phase-chip-detailed_design]", text: /Design détaillé 1/
    assert_select "[data-testid=row-phase]", text: "Design détaillé"

    get conceptio_designs_path(phase: "detailed_design")
    assert_select "[data-testid=design-row]", count: 1
    # #1060 — le nom du chantier n'est plus un `h2` de carte mais le lien de sa
    # ligne : le tableau porte un seul en-tête, celui de la colonne.
    assert_select "[data-testid=design-row-link]", text: chantier.name
  end

  # T9 (ISC-508, D1) — les axes conservés de l'import legacy s'affichent sur la
  # fiche ; un design né dans Terranova (sans axes) ne porte aucun badge.
  test "the sheet wears the legacy type and kind badges only when present" do
    get conception_tool_path(@design, creator: @user)
    assert_select "[data-testid=design-type-badge]", count: 0
    assert_select "[data-testid=design-kind-badge]", count: 0

    @design.update!(design_project_type: "prive", design_kind: "client")
    get conception_tool_path(@design, creator: @user)
    assert_select "[data-testid=design-type-badge]", text: "Privé"
    assert_select "[data-testid=design-kind-badge]", text: "Client"
  end

  test "the sheet edits the terrain surface and the editor header wears it" do
    patch project_design_path(@design), params: { project: { design_area_m2: "8200" } }
    assert_redirected_to project_conception_path(@design)
    assert_equal 8200.0, @design.reload.design_area_m2.to_f

    get project_conception_editor_path(@design)
    assert_select "[data-testid=editor-area]", text: "0,82 ha"

    patch project_design_path(@design), params: { project: { design_area_m2: "320" } }
    get project_conception_editor_path(@design)
    assert_select "[data-testid=editor-area]", text: "320 m²"
  end

  test "the sheet shows total plants from compositions" do
    scene = Recording.compose!(bucket: @design, creator: @user,
                               recordable: Concept.new(width_m: 10, height_m: 10), title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: scene, position: 99)
    patch_rec = Recording.compose!(bucket: @design, creator: @user, parent: scene,
                                   recordable: Patch.new(name: "Verger", vertices: [ [ 0, 0 ], [ 1, 0 ], [ 1, 1 ] ]), title: "Verger")
    item = Recording.compose!(bucket: @design, creator: @user,
                              recordable: PaletteItem.new(name: "Ribes nigrum", strata: "shrub"), title: "Cassis")
    Recording.compose!(bucket: @design, creator: @user, parent: patch_rec,
                       recordable: PatchItem.new(palette_item: item.recordable, quantity: 45), title: nil)

    get conception_tool_path(@design, creator: @user)
    assert_select "[data-testid=plants-total]", text: "45"
  end

  # #1059 (ISC-950) — CE TEST TOMBE PILE SUR LA LIGNE DE PARTAGE.
  #
  # Les deux routes qu'il exerçait sont exactement celles que la décision de
  # Michael sépare : le PASSAGE DE PHASE est un geste de coordination (en
  # réunion, on fait avancer le chantier qu'on regarde), la SURFACE DU TERRAIN
  # n'en est pas un (c'est un fait du chantier, pas une décision de réunion).
  # Le test disait 404 aux deux ; il dit maintenant oui à l'un, non à l'autre.
  test "sur un chantier coordonné : la phase passe, la surface du terrain non" do
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")
    autre = Project.create!(hub: @hub, name: "Fermé", kind: "design", creator: users(:two), access: "invite_only")
    autre.project_memberships.find_or_create_by!(user: users(:two))

    # #1170 — ce geste-ci PASSE alors que l'auteur n'est pas membre : c'est
    # l'exception gouvernée d'ISC-950, déclarée par
    # `ProjectWriteGuarded.geste_gouverne_ailleurs` dans le contrôleur.
    assert_difference -> { PhaseTransition.count }, 1 do
      post project_phase_transitions_path(autre), params: { phase_transition: { to_phase: "offer" } }
    end
    assert_equal "offer", autre.reload.design_phase

    patch project_design_path(autre), params: { project: { design_area_m2: "1" } }
    assert_not response.successful?
    assert_equal I18n.t("conceptio.editor.roles.coordination_read_only"), flash[:alert]
    assert_nil autre.reload.design_area_m2
  end

  test "sans grant, les deux routes du cycle de vie restent en 404" do
    etranger = User.create!(email_address: "etranger.cycle@terranova.test", password: "password", full_name: "Éric Étranger")
    Membership.create!(user: etranger, hub: @hub, role: "member")
    autre = Project.create!(hub: @hub, name: "Fermé", kind: "design", creator: users(:two), access: "invite_only")

    sign_in_as etranger
    post switch_hub_path(@hub)
    post project_phase_transitions_path(autre), params: { phase_transition: { to_phase: "offer" } }
    assert_response :not_found
    patch project_design_path(autre), params: { project: { design_next_step: "Piraté" } }
    assert_response :not_found
    assert_predicate autre.reload.design_next_step, :blank?
  end
end
