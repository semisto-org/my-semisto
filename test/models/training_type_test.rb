require "test_helper"

# Phase 6b.2a — TrainingType : référentiel hub-scopé (ISC-204) avec couleur figée.
class TrainingTypeTest < ActiveSupport::TestCase
  setup { @hub = hubs(:wallonie) }

  test "hub-scopé : refuse la création sans hub" do
    assert_predicate TrainingType, :hub_scoped?
    type = TrainingType.new(name: "Stage")
    assert_not type.valid?
    assert_includes type.errors.attribute_names, :hub
  end

  test "couleur par défaut valide" do
    type = @hub.training_types.create!(name: "Stage")
    assert_equal "#6B7280", type.color
  end

  test "refuse une couleur hors palette" do
    type = @hub.training_types.new(name: "Stage", color: "#123456")
    assert_not type.valid?
    assert_includes type.errors.attribute_names, :color
  end

  test "nom unique par hub (insensible à la casse)" do
    @hub.training_types.create!(name: "Stage d'initiation")
    assert_not @hub.training_types.new(name: "STAGE D'INITIATION").valid?
  end

  test "isolation : le même nom est libre dans un autre hub" do
    @hub.training_types.create!(name: "Stage")
    assert hubs(:catalunya).training_types.new(name: "Stage").valid?
  end

  # ── Gabarit (parité legacy academy_training_types) ───────────────────────────

  test "catégories par défaut : format « Label | prix | acompte | places » → structuré (cents)" do
    type = @hub.training_types.create!(name: "Stage",
      default_categories: "Adulte | 120 | 30 | 12\nEnfant | 60 |  | 8\n")
    cats = type.reload.default_categories
    assert_equal 2, cats.size
    assert_equal({ label: "Adulte", price_cents: 12000, deposit_cents: 3000, max_spots: 12 }, cats.first)
    assert_equal 6000, cats.second[:price_cents]
    assert_nil cats.second[:deposit_cents] # acompte vide → absent
    # Round-trip texte pour re-remplir le formulaire.
    assert_includes type.default_categories_text, "Adulte | 120 | 30 | 12"
  end

  test "packs par défaut : format « Nom | prix | acompte » → structuré" do
    type = @hub.training_types.create!(name: "Stage", default_packs: "Week-end | 240 | 60")
    assert_equal({ name: "Week-end", price_cents: 24000, deposit_cents: 6000 }, type.reload.default_packs.first)
  end

  test "formateurs par défaut : ids nettoyés + résolus en contacts du hub" do
    c = @hub.contacts.create!(kind: "person", first_name: "Iris", last_name: "Formatrice")
    type = @hub.training_types.create!(name: "Stage", trainer_ids: [ "", c.id.to_s, c.id.to_s ])
    assert_equal [ c.id ], type.reload.trainer_ids
    assert_equal [ c ], type.default_trainers.to_a
  end

  test "accepte aussi un tableau de hashes (import legacy)" do
    type = @hub.training_types.create!(name: "Stage",
      default_categories: [ { "label" => "Adulte", "price_cents" => 12000 } ])
    assert_equal "Adulte", type.reload.default_categories.first[:label]
  end
end
