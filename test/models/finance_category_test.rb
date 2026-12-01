require "test_helper"

# Administratio — référentiel géré des catégories de dépenses/recettes (#387).
class FinanceCategoryTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @other_hub = Hub.where.not(id: @hub.id).first || Hub.create!(name: "Autre", slug: "autre-fc")
  end

  test "le kind est contraint au référentiel" do
    assert_not FinanceCategory.new(hub: @hub, label: "Bidon", kind: "nawak").valid?
    FinanceCategory::KINDS.each do |kind|
      assert FinanceCategory.new(hub: @hub, label: "Cat #{kind}", kind: kind).valid?
    end
  end

  test "le libellé est unique par hub, sans distinction de casse ni d'espaces" do
    @hub.finance_categories.create!(label: "Matériel")
    assert_not @hub.finance_categories.new(label: "matériel").valid?
    assert_not @hub.finance_categories.new(label: "  Matériel  ").valid?
    # …mais un autre hub garde son propre référentiel (ISC-204).
    assert @other_hub.finance_categories.new(label: "Matériel").valid?
  end

  test "labels_for ne rend que les catégories actives du hub, du bon côté" do
    @hub.finance_categories.create!(label: "Loyer", kind: "expense", position: 0)
    @hub.finance_categories.create!(label: "Subsides", kind: "revenue", position: 1)
    @hub.finance_categories.create!(label: "Divers", kind: "both", position: 2)
    @hub.finance_categories.create!(label: "Obsolète", kind: "expense", position: 3, enabled: false)
    @other_hub.finance_categories.create!(label: "Fuite", kind: "both")

    assert_equal [ "Loyer", "Divers" ], FinanceCategory.labels_for(@hub, "expense")
    assert_equal [ "Subsides", "Divers" ], FinanceCategory.labels_for(@hub, "revenue")
    assert_not_includes FinanceCategory.labels_for(@hub, "expense"), "Fuite"
    assert_not_includes FinanceCategory.labels_for(@hub, "expense"), "Obsolète"
  end

  test "la catégorie d'une pièce reste du texte libre (pas de FK)" do
    expense = @hub.expenses.create!(name: "Achat hors référentiel", amount_excl_vat_euros: "10",
                                    vat_rate: "21", status: "paid", category: "Inventée à la volée")
    assert_equal "Inventée à la volée", expense.reload.category
    assert_empty @hub.finance_categories.where(label: "Inventée à la volée")
  end
end
