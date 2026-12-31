require "test_helper"

# Nurserio (P.3) — gestion de stock minimale v1 : CRUD des lots + changement de
# statut. La règle « date OU étiquette en production » fait foi côté modèle.
class NurserioBatchesTest < ActionDispatch::IntegrationTest
  include NurserioTestHelper

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "nurserio", hub: @hub)
    @site = create_site(hub: @hub, name: "Pépinière des 4 Sources")
    @species = create_species(latin: "Prunus avium")
    @container = create_container(hub: @hub, name: "Godet 9", short_name: "G9")
  end

  test "la liste des lots rend le tableau" do
    create_batch(hub: @hub, site: @site, species: @species, container: @container, available: 8)
    get nurserio_lots_path
    assert_response :success
    assert_select "[data-testid=lots-table]"
  end

  test "créer un lot" do
    assert_difference -> { Nursery::StockBatch.count }, 1 do
      post nurserio_lots_path, params: { stock_batch: {
        site_id: @site.id, species_id: @species.id, container_id: @container.id,
        quantity: 20, available_quantity: 20, status: "available", growth_stage: "young", price_euros: "9,50"
      } }
    end
    assert_redirected_to nurserio_lots_path
    batch = Nursery::StockBatch.order(:id).last
    assert_equal 950, batch.price_cents
    assert_equal @site.id, batch.site_id
  end

  test "un lot en production sans date ni étiquette est refusé" do
    assert_no_difference -> { Nursery::StockBatch.count } do
      post nurserio_lots_path, params: { stock_batch: {
        site_id: @site.id, species_id: @species.id, status: "in_production", growth_stage: "young"
      } }
    end
    assert_response :unprocessable_entity
    assert_select "[data-testid=lot-errors]"
  end

  test "un lot en production avec une date est accepté" do
    assert_difference -> { Nursery::StockBatch.count }, 1 do
      post nurserio_lots_path, params: { stock_batch: {
        site_id: @site.id, species_id: @species.id, status: "in_production", growth_stage: "young",
        expected_availability_on: (Date.current + 60).to_s
      } }
    end
  end

  test "modifier un lot" do
    batch = create_batch(hub: @hub, site: @site, species: @species, available: 5)
    patch nurserio_lot_path(batch), params: { stock_batch: { available_quantity: 12, site_id: @site.id } }
    assert_redirected_to nurserio_lots_path
    assert_equal 12, batch.reload.available_quantity
  end

  test "changer le statut d'un lot" do
    batch = create_batch(hub: @hub, site: @site, species: @species, available: 5, status: "available")
    patch status_nurserio_lot_path(batch), params: { status: "sold_out" }
    assert_redirected_to nurserio_lots_path
    assert_equal "sold_out", batch.reload.status
  end

  test "isolation hub : lot d'un autre hub → 404" do
    other_site = create_site(hub: hubs(:catalunya))
    other = create_batch(hub: hubs(:catalunya), site: other_site, available: 1)
    get edit_nurserio_lot_path(other)
    assert_response :not_found
  end
end
