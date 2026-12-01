require "test_helper"

# P.1 — Legacy::NurserioImporter + sous-importeurs Legacy::Nurserio::*. Données legacy
# SYNTHÉTIQUES inline (patron administratio_importer_test) : chaque `row` imite une
# ligne du snapshot prod. Hub cible : hubs(:wallonie).
class LegacyNurserioImporterTest < ActiveSupport::TestCase
  setup { @hub = hubs(:wallonie) }

  def importer = Legacy::NurserioImporter.new(hub: @hub)

  # --- Lignes legacy synthétiques -------------------------------------------
  def site_row(o = {})
    { id: 1, name: "Pépinière des 4 Sources", nursery_type: "semisto", integration: "platform",
      is_pickup_point: true, contact_email: "pepiniere@example.com", city: "Yvoir",
      postal_code: "5530", country: "BE" }.merge(o)
  end

  def container_row(o = {})
    { id: 1, name: "Godet 9", short_name: "G9", volume_liters: "0.9", sort_order: 1 }.merge(o)
  end

  def batch_row(o = {})
    { id: 1, nursery_id: 1, species_id: 10, species_name: "Malus domestica", variety_id: nil,
      variety_name: nil, container_id: 1, quantity: 20, available_quantity: 18, reserved_quantity: 2,
      growth_stage: "young", status: "available", price: "12.50", accepts_semos: false }.merge(o)
  end

  def order_row(o = {})
    { id: 1, customer_name: "Alice", customer_email: "one@example.com", customer_phone: "+3200",
      is_member: true, price_level: "standard", status: "ready", order_number: "PEP-2024-0042",
      pickup_nursery_id: 1, subtotal: "25.00", total: "25.00",
      prepared_at: Time.utc(2024, 3, 1, 9), ready_at: Time.utc(2024, 3, 2, 9) }.merge(o)
  end

  def line_row(o = {})
    { id: 1, order_id: 1, stock_batch_id: 1, quantity: 2, unit_price: "12.50",
      species_name: "Malus domestica", container_name: "G9" }.merge(o)
  end

  # --- Résolution Planto -----------------------------------------------------
  test "lot : espèce résolue par LegacyRef Planto ; variété par nom latin" do
    apple = Plant::Species.create!(latin_name: "Malus domestica", plant_type: "tree")
    LegacyRef.link!("plant_species", 10, apple)
    reinette = Plant::Variety.create!(latin_name: "Malus domestica 'Reinette'", species: apple)

    importer.run(sites: [ site_row ], containers: [ container_row ],
                 stock_batches: [ batch_row(variety_name: "Malus domestica 'Reinette'") ])

    batch = LegacyRef.for("nursery_stock_batches", 1).new_record
    assert_equal apple, batch.species
    assert_equal reinette, batch.variety
    assert_equal @hub, batch.hub # hub atteint via le site
    assert_equal [ 20, 18, 2, 1250 ], [ batch.quantity, batch.available_quantity, batch.reserved_quantity, batch.price_cents ]
  end

  test "lot : espèce résolue par correspondance NOM LATIN quand aucun LegacyRef" do
    Plant::Species.create!(latin_name: "Prunus avium", plant_type: "tree")
    importer.run(sites: [ site_row ], stock_batches: [ batch_row(species_id: nil, species_name: "prunus avium") ])
    assert_equal "Prunus avium", LegacyRef.for("nursery_stock_batches", 1).new_record.species.latin_name
  end

  test "espèce non résolue : lot DIFFÉRÉ, non-résolu consigné, réparé au rejeu" do
    imp = importer
    imp.run(sites: [ site_row ], stock_batches: [ batch_row(species_id: 99, species_name: "Inconnu xyz") ])

    assert_nil LegacyRef.for("nursery_stock_batches", 1) # différé (FK requise non résolue)
    assert_equal 1, imp.stock_batch_importer.species_unresolved
    assert LegacyUnresolvedRef.exists?(from_table: "nursery_stock_batches", target_table: "plant_species", target_legacy_id: "99")

    # Planto arrive → rejeu → le lot se crée (healing de l'étrangleur).
    sp = Plant::Species.create!(latin_name: "Malus inconnu", plant_type: "tree")
    LegacyRef.link!("plant_species", 99, sp)
    importer.run(sites: [ site_row ], stock_batches: [ batch_row(species_id: 99) ])
    assert_equal sp, LegacyRef.for("nursery_stock_batches", 1).new_record.species
  end

  # --- Commandes -------------------------------------------------------------
  test "commande : Member résolu par email, numéro PEP et statut préservés" do
    seed_catalog
    importer.run(**catalog_collections.merge(orders: [ order_row ], order_lines: [ line_row ]))

    order = LegacyRef.for("nursery_orders", 1).new_record
    assert_equal members(:one_member), order.member
    assert order.is_member
    assert_equal "PEP-2024-0042", order.order_number # préservé tel quel
    assert_equal "ready", order.status               # préservé
    assert_equal @hub, order.hub
    assert_equal Time.utc(2024, 3, 2, 9), order.ready_at

    line = order.order_lines.sole
    assert_equal 2, line.quantity
    assert_equal 1250, line.unit_price_cents
    assert_equal "G9", line.container_name
  end

  test "commande anonyme : member nil + snapshot conservé ; « picked-up » → picked_up" do
    seed_catalog
    importer.run(**catalog_collections.merge(orders: [
      order_row(id: 2, customer_email: "ghost@example.com", status: "picked-up", order_number: "PEP-2024-0043")
    ]))
    order = LegacyRef.for("nursery_orders", 2).new_record
    assert_nil order.member
    assert_equal "ghost@example.com", order.customer_email
    assert_equal "picked_up", order.status
  end

  # --- Idempotence + sites ---------------------------------------------------
  test "rejeu×2 = zéro doublon (idempotence LegacyRef)" do
    seed_catalog
    cols = catalog_collections.merge(orders: [ order_row ], order_lines: [ line_row ])
    importer.run(**cols)
    assert_no_difference [ "Nursery::Site.count", "Nursery::Container.count", "Nursery::StockBatch.count",
                           "Nursery::Order.count", "Nursery::OrderLine.count" ] do
      importer.run(**cols)
    end
  end

  test "site partenaire en intégration manuelle masque ses quantités" do
    importer.run(sites: [ site_row(id: 2, name: "Partenaire", nursery_type: "partner", integration: "manual") ])
    site = LegacyRef.for("nursery_nurseries", 2).new_record
    assert site.partner?
    assert site.hides_quantities?
  end

  private

  def seed_catalog
    apple = Plant::Species.create!(latin_name: "Malus domestica", plant_type: "tree")
    LegacyRef.link!("plant_species", 10, apple)
  end

  def catalog_collections
    { sites: [ site_row ], containers: [ container_row ], stock_batches: [ batch_row ] }
  end
end
