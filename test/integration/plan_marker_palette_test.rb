require "test_helper"

# ISC-26 — le LIEN marqueur↔item de palette. La colonne `palette_item_id`
# existait (dormante : permise par les contrôleurs web ET API, jamais offerte
# par l'UI, jamais bornée) — le motif spine-invariants : un id forgé pointait
# l'item d'un autre projet, voire d'un autre hub. La garde vit sur la SPINE
# (les deux chemins de création composent un Recording).
class PlanMarkerPaletteTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Jardin-forêt école", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
    @plan = Recording.compose!(bucket: @project, creator: @user,
                               parent: @project.install_tool!(kind: "plan", name: "Plan", creator: @user).root_recording,
                               recordable: Concept.new, title: "Plan de la cour")
    palette_root = @project.install_tool!(kind: "palette", name: "Palette", creator: @user).root_recording
    @item = Recording.compose!(bucket: @project, creator: @user, parent: palette_root,
                               recordable: PaletteItem.new(strata: "canopy", name: "Castanea sativa"),
                               title: "Castanea sativa").recordable
  end

  test "a marker links to a palette item of the same project" do
    post concept_plant_markers_path(@plan),
         params: { plant_marker: { x: 0.4, y: 0.6, species_name: "Châtaignier",
                                   palette_item_id: @item.id } }
    marker = @plan.children.where(recordable_type: "PlantMarker").last.recordable
    assert_equal @item.id, marker.palette_item_id
    # Le rendu du marqueur, lui, vit dans l'éditeur « Conception » (epic #1014) —
    # la page de l'outil ne le redessine plus.
  end

  test "an item from another project is refused at the spine" do
    autre = Project.create!(hub: @hub, name: "Autre jardin", kind: "design", creator: @user)
    autre.project_memberships.create!(user: @user)
    racine = autre.install_tool!(kind: "palette", name: "Palette", creator: @user).root_recording
    etranger = Recording.compose!(bucket: autre, creator: @user, parent: racine,
                                  recordable: PaletteItem.new(strata: "shrub", name: "Ribes nigrum"),
                                  title: "Ribes nigrum").recordable

    assert_no_difference -> { PlantMarker.count } do
      post concept_plant_markers_path(@plan),
           params: { plant_marker: { x: 0.1, y: 0.1, species_name: "Cassis",
                                     palette_item_id: etranger.id } }
    end
    assert_redirected_to concept_path(@plan)
  end

  # Epic #1014 (ISC-843) — la page de `/concepts/:id` était un second éditeur au
  # rabais : elle reposait le fond de plan et proposait un formulaire de marqueur
  # avec la palette du projet, doublon exact de l'éditeur plein écran. Elle est
  # devenue le TABLEAU DE BORD de la conception ; ces deux surfaces ont disparu et
  # ne doivent pas revenir par la fenêtre.
  test "la page de l'outil ne rejoue plus l'éditeur" do
    get concept_path(@plan)

    assert_response :success
    assert_select "select[name='plant_marker[palette_item_id]']", count: 0
    assert_select "[data-testid=background-replace]", count: 0
    # Ce qu'elle porte à la place : l'état du chantier.
    assert_select "[data-testid=design-phase-badge]"
    assert_select "[data-testid=palette-count]", text: "1"
  end

  test "free-text species without an item still works" do
    post concept_plant_markers_path(@plan),
         params: { plant_marker: { x: 0.2, y: 0.3, species_name: "À déterminer" } }
    marker = @plan.children.where(recordable_type: "PlantMarker").last.recordable
    assert_nil marker.palette_item_id
  end
end
