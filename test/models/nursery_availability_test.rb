require "test_helper"

# 7b.4-V1 T8a (ISC-506, D6) — la dispo pépinière en lecture : mapping des lots
# (En stock / Sur commande / Rupture), fallback espèce, hub-scoping, fraîcheur.
class NurseryAvailabilityTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @site = Nursery::Site.create!(hub: @hub, name: "Pépinière-école")
    @species = Plant::Species.create!(latin_name: "Ribes nigrum")
    @variety = Plant::Variety.create!(latin_name: "Titania", species: @species)
    @item = PaletteItem.new(id: 42, name: "Ribes nigrum 'Titania'", strata: "shrub", variety: @variety)
  end

  def lot!(status:, available: 0, variety: @variety, species: @species, site: @site)
    Nursery::StockBatch.create!(site: site, species: species, variety: variety,
                                status: status, growth_stage: "young",
                                quantity: [ available, 1 ].max, available_quantity: available, reserved_quantity: 0,
                                expected_availability_on: (status == "in_production" ? Date.current + 60 : nil))
  end

  test "available lots with quantity read as in stock, summed" do
    lot!(status: "available", available: 12)
    lot!(status: "available", available: 5)
    entry = NurseryAvailability.for([ @item ], hub: @hub)[42]
    assert_equal [ "in_stock", 17 ], [ entry.status, entry.quantity ]
    assert entry.fresh_at.present?
  end

  test "in production only reads as on order, exhausted reads as out, no lot reads as absent" do
    assert_empty NurseryAvailability.for([ @item ], hub: @hub) # aucun lot → absent, pas une rupture

    lot!(status: "in_production")
    assert_equal "on_order", NurseryAvailability.for([ @item ], hub: @hub)[42].status

    Nursery::StockBatch.update_all(status: "sold_out")
    assert_equal "out", NurseryAvailability.for([ @item ], hub: @hub)[42].status
  end

  test "species-level lots back a variety without its own lots" do
    lot!(status: "available", available: 3, variety: nil)
    assert_equal "in_stock", NurseryAvailability.for([ @item ], hub: @hub)[42].status
  end

  test "lots of another hub are invisible and unattached items are skipped" do
    autre_site = Nursery::Site.create!(hub: hubs(:catalunya), name: "Ailleurs")
    lot!(status: "available", available: 9, site: autre_site)
    assert_empty NurseryAvailability.for([ @item ], hub: @hub)

    libre = PaletteItem.new(id: 43, name: "Saisie libre", strata: "shrub")
    assert_empty NurseryAvailability.for([ libre ], hub: @hub)
  end
end
