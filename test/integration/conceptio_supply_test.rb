require "test_helper"

# 7b.4-V1 T8a (ISC-506) — le stock en lecture par les écrans : la vue
# Approvisionnement (badges + fraîcheur), l'alerte Appro au dashboard, la
# dispo du drawer pépinière, l'export en clair. Aucune écriture.
class ConceptioSupplyTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt Dupont", kind: "design", creator: @user, access: "all_access")
    @scene = Recording.compose!(bucket: @design, creator: @user,
                                recordable: Concept.new(width_m: 10, height_m: 10), title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: @scene, position: 99)

    @site = Nursery::Site.create!(hub: @hub, name: "Pépinière-école")
    @species = Plant::Species.create!(latin_name: "Ribes nigrum")
    @variety = Plant::Variety.create!(latin_name: "Titania", species: @species)
    @cassis = Recording.compose!(bucket: @design, creator: @user,
                                 recordable: PaletteItem.new(name: "x", common_name: "Cassissier", strata: "shrub", variety: @variety, status: "validated"),
                                 title: "Cassissier")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def lot!(status:, available: 0)
    Nursery::StockBatch.create!(site: @site, species: @species, variety: @variety,
                                status: status, growth_stage: "young",
                                quantity: [ available, 1 ].max, available_quantity: available, reserved_quantity: 0,
                                expected_availability_on: (status == "in_production" ? Date.current + 60 : nil))
  end

  test "the supply view wears the availability badge, quantity and freshness" do
    lot!(status: "available", available: 17)
    get project_conception_editor_path(@design, tab: "palette", view: "supply")
    assert_select "[data-testid=availability-#{@cassis.id}]", text: "En stock · 17"
    assert_select "[data-testid=supply-freshness]", text: /Dispo pépinière lue sur les lots Nurserio du hub/
  end

  test "a composed out-of-stock specimen raises the canonical blocking supply alert" do
    lot!(status: "sold_out")
    patch_rec = Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                                   recordable: Patch.new(name: "Verger", vertices: [ [ 0, 0 ], [ 1, 0 ], [ 1, 1 ] ]), title: "Verger")
    Recording.compose!(bucket: @design, creator: @user, parent: patch_rec,
                       recordable: PatchItem.new(palette_item: @cassis.recordable, quantity: 10), title: nil)

    get project_conception_editor_path(@design, tab: "patches")
    assert_select "[data-testid=alert-count-blocking]", text: /1 Bloquant/
    assert_select "[data-testid=alert-row]", text: /Cassissier est en rupture à la pépinière\./
    assert_select "[data-testid=alert-row]", text: /Appro/
  end

  test "the nursery drawer carries the availability chip per variety" do
    lot!(status: "in_production")
    get conception_nursery_path(design_id: @design.id, q: "titania")
    assert_select "[data-testid=drawer-availability-#{@variety.id}]", text: "Sur commande"
  end

  test "the csv export spells the availability out" do
    lot!(status: "available", available: 4)
    get project_palette_export_path(@design, format: :csv, view: "supply")
    rows = CSV.parse(response.body)
    assert_equal "En stock", rows.last[2]
  end
end
