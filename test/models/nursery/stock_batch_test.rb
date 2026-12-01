require "test_helper"

# P.1 — lot : FK Planto, disponibilité en production, soft-delete + restrict.
class Nursery::StockBatchTest < ActiveSupport::TestCase
  include NurserioTestHelper

  test "en production : une date OU une étiquette de disponibilité est requise" do
    batch = create_batch.tap { |b| b.update_columns(status: "available") }
    batch.status = "in_production"
    assert_not batch.valid?
    assert batch.errors[:base].present?

    batch.availability_label = "Automne 2026"
    assert batch.valid?
  end

  test "hub atteint via le site + prix en euros" do
    batch = create_batch(price_euros: "8,50")
    assert_equal nursery_hub, batch.hub
    assert_equal 850, batch.price_cents
    assert_in_delta 8.5, batch.price_euros, 0.001
  end

  test "soft-delete non destructif ; destruction refusée si référencé (restrict)" do
    batch = create_batch(available: 5)
    order = create_order(site: batch.site)
    add_line(order, batch, quantity: 1)

    batch.soft_delete!
    assert batch.discarded?
    assert Nursery::StockBatch.exists?(batch.id) # toujours là (historique)

    assert_not batch.destroy # restrict_with_error : une ligne le référence
    assert batch.errors[:base].present?
    assert Nursery::StockBatch.exists?(batch.id)
  end
end
