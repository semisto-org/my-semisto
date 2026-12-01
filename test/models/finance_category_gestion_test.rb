require "test_helper"

# 2026-10-22 — Administratif › Catégories : renommer et supprimer déplacent les
# pièces (journalisées, verrou d'exercice respecté) ; libellés système figés ;
# ordre parmi les catégories du même état.
class FinanceCategoryGestionTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    Current.user = @user
    @structure = Structure.default_for(@hub)
  end

  teardown { Current.reset }

  def expense!(category, date: Date.new(2026, 3, 2))
    @hub.expenses.create!(name: "Terreau", amount_excl_vat_euros: "100", vat_rate: "21",
                          status: "processing", invoice_date: date, category: category)
  end

  def revenue!(category, date: Date.new(2026, 3, 2))
    @hub.revenues.create!(name: "Don", amount_excl_vat_cents: 5_000, vat_rate: "0",
                          status: "received", date: date, received_at: date, category: category)
  end

  test "renommer déplace les pièces qui portent le libellé, casse et espaces ignorés, et le journal le garde" do
    category = @hub.finance_categories.create!(label: "Matériel")
    a = expense!("Matériel")
    b = expense!(" matériel ")
    autre = expense!("Loyer")

    outcome = category.modify!(label: "Matériel & outillage")

    assert_equal 2, outcome.moved
    assert_equal 0, outcome.kept
    assert_equal "Matériel & outillage", a.reload.category
    assert_equal "Matériel & outillage", b.reload.category
    assert_equal "Loyer", autre.reload.category
    assert FinanceAuditEvent.for_piece(a).where(action: "updated").exists?
  end

  test "une pièce d'un exercice clôturé garde l'ancien libellé" do
    category = @hub.finance_categories.create!(label: "Matériel")
    year = @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    ancienne = expense!("Matériel", date: Date.new(2025, 3, 2))
    year.close!(by: @user)
    nouvelle = expense!("Matériel")

    outcome = category.modify!(label: "Outillage")

    assert_equal [ 1, 1 ], [ outcome.moved, outcome.kept ]
    assert_equal "Matériel", ancienne.reload.category
    assert_equal "Outillage", nouvelle.reload.category
  end

  test "renommer une recette recalcule sa rubrique légale devinée" do
    category = @hub.finance_categories.create!(label: "Divers", kind: "revenue")
    piece = revenue!("Divers")
    assert_equal "autres", piece.legal_rubric
    category.modify!(label: "Dons")
    assert_equal "dons_legs", piece.reload.legal_rubric
  end

  test "supprimer une catégorie sans pièce la retire" do
    category = @hub.finance_categories.create!(label: "Vide")
    outcome = category.remove!
    assert_equal :deleted, outcome.result
    assert_not FinanceCategory.exists?(category.id)
  end

  test "supprimer une catégorie utilisée exige une catégorie qui reçoit ses pièces" do
    category = @hub.finance_categories.create!(label: "Matériel")
    cible = @hub.finance_categories.create!(label: "Fournitures")
    piece = expense!("Matériel")
    recette = revenue!("Matériel")

    error = assert_raises(ActiveRecord::RecordInvalid) { category.remove! }
    assert error.record.errors.of_kind?(:base, :in_use)
    assert FinanceCategory.exists?(category.id)

    outcome = category.remove!(replacement: cible)
    assert_equal [ :deleted, 2, 0 ], [ outcome.result, outcome.moved, outcome.kept ]
    assert_equal "Fournitures", piece.reload.category
    assert_equal "Fournitures", recette.reload.category
    assert_not FinanceCategory.exists?(category.id)
  end

  test "si des pièces gardent le libellé (exercice clôturé), la catégorie est archivée au lieu d'être supprimée" do
    category = @hub.finance_categories.create!(label: "Matériel")
    cible = @hub.finance_categories.create!(label: "Fournitures")
    year = @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    expense!("Matériel", date: Date.new(2025, 6, 1))
    year.close!(by: @user)
    expense!("Matériel")

    outcome = category.remove!(replacement: cible)
    assert_equal [ :archived, 1, 1 ], [ outcome.result, outcome.moved, outcome.kept ]
    assert_not category.reload.enabled?
  end

  test "un libellé posé par My Semisto ne se renomme pas et ne se supprime pas, mais s'archive" do
    category = @hub.finance_categories.create!(label: MileageClaim::EXPENSE_CATEGORY, kind: "expense")
    assert category.system?
    assert_raises(ActiveRecord::RecordInvalid) { category.modify!(label: "Voyages") }
    assert_equal MileageClaim::EXPENSE_CATEGORY, category.reload.label
    assert_raises(ActiveRecord::RecordInvalid) { category.remove! }
    category.modify!(enabled: false)
    assert_not category.reload.enabled?
    category.modify!(kind: "both")
    assert_equal "both", category.reload.kind
  end

  test "monter et descendre parmi les catégories du même état" do
    a = @hub.finance_categories.create!(label: "A", position: 0)
    archivee = @hub.finance_categories.create!(label: "Z", position: 1, enabled: false)
    b = @hub.finance_categories.create!(label: "B", position: 2)
    c = @hub.finance_categories.create!(label: "C", position: 3)

    assert b.move!("up")
    assert_equal %w[B A C], @hub.finance_categories.active.ordered.pluck(:label)
    assert_not b.reload.move!("up"), "déjà en tête"
    assert c.reload.move!("up")
    assert_equal %w[B C A], @hub.finance_categories.active.ordered.pluck(:label)
    assert_not archivee.reload.move!("down"), "seule de son état"
  end

  test "usage_for compte dépenses et recettes par libellé, sans fuite entre hubs" do
    expense!("Matériel")
    expense!("matériel")
    revenue!("Matériel")
    autre_hub = Hub.where.not(id: @hub.id).first
    usage = FinanceCategory.usage_for(@hub)
    assert_equal 2, usage["matériel"][:expenses]
    assert_equal 1, usage["matériel"][:revenues]
    assert_empty FinanceCategory.usage_for(autre_hub).keys & [ "matériel" ] if autre_hub
  end
end
