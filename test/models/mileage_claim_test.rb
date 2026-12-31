require "test_helper"

# Issue #372 — le modèle des notes de frais kilométriques : montant TOUJOURS dérivé
# (km × tarif), tarif copié du hub à la création, séquence `KM-n` par hub,
# transitions de statut, et génération de l'Expense de remboursement au paiement.
class MileageClaimTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:two)   # membre simple du hub
    @admin = users(:one)  # admin du hub
  end

  def claim(attrs = {})
    @hub.mileage_claims.create!({ user: @user, kilometers: 100, period: "01-03/2026" }.merge(attrs))
  end

  test "le montant se dérive des kilomètres et du tarif du hub" do
    c = claim
    assert_equal 42, c.rate_cents
    assert_equal 4200, c.amount_cents
  end

  test "le tarif est COPIÉ à la création : indexer le hub ne réécrit pas les notes" do
    old = claim
    @hub.update!(mileage_rate_cents: 50)
    fresh = claim(kilometers: 10)

    assert_equal 42, old.reload.rate_cents
    assert_equal 50, fresh.rate_cents
    assert_equal 500, fresh.amount_cents
  end

  test "le montant n'est jamais saisi : une valeur fournie est écrasée" do
    c = claim(amount_cents: 999_999)
    assert_equal 4200, c.amount_cents
  end

  test "la séquence KM-n s'incrémente par hub et reste unique" do
    first = claim
    second = claim
    other_hub = hubs(:catalunya).mileage_claims.create!(user: users(:one), kilometers: 5, period: "2026")

    assert_equal first.sequence_number + 1, second.sequence_number
    assert_equal "KM-#{first.sequence_number}", first.reference
    assert_equal 1, other_hub.sequence_number, "chaque hub a sa propre séquence"

    dup = @hub.mileage_claims.new(user: @user, kilometers: 3, period: "x", sequence_number: first.sequence_number)
    assert_not dup.valid?
  end

  test "les kilomètres doivent être strictement positifs" do
    assert_not @hub.mileage_claims.new(user: @user, kilometers: 0, period: "x").valid?
    assert_not @hub.mileage_claims.new(user: @user, kilometers: -5, period: "x").valid?
  end

  test "un admin décide des notes des autres ; un non-admin ne décide de rien" do
    c = claim
    assert c.decidable_by?(@admin)
    assert_not c.decidable_by?(@user), "un membre simple ne décide pas"
  end

  test "un admin ne s'auto-approuve pas SAUF si le hub n'a qu'un seul admin" do
    own = @hub.mileage_claims.create!(user: @admin, kilometers: 10, period: "2026")
    assert own.decidable_by?(@admin), "hub mono-admin : l'auto-approbation est permise"

    @hub.memberships.find_by(user: @user).update!(role: "admin") # second admin
    assert_not own.reload.decidable_by?(@admin)
  end

  test "marquer payée crée l'Expense de remboursement au montant exact" do
    c = claim
    c.approve!(by: @admin)

    assert_difference -> { @hub.expenses.count }, 1 do
      c.mark_paid!(on: Date.new(2026, 4, 15))
    end

    expense = c.reload.expense
    assert_equal "paid", c.status
    assert_equal 4200, expense.total_incl_vat_cents, "TTC = montant de la note (pas de TVA sur un remboursement)"
    assert_equal 0, expense.vat_cents
    assert_equal "reimbursement", expense.payment_type
    assert_equal "Déplacements", expense.category
    assert_equal "paid", expense.status
    assert_equal Date.new(2026, 4, 15), expense.payment_date
    assert_equal @user.display_name, expense.supplier
  end

  test "marquer payée est idempotent et refusé hors du statut approuvé" do
    c = claim
    # une note non approuvée ne se paie pas
    assert_raises(ActiveRecord::RecordInvalid) { c.mark_paid! }

    c.approve!(by: @admin)
    c.mark_paid!
    assert_no_difference -> { @hub.expenses.count } do
      c.mark_paid!
    end
  end

  test "une note payée n'est ni supprimable ni décidable" do
    c = claim
    c.approve!(by: @admin)
    c.mark_paid!

    assert_no_difference -> { @hub.mileage_claims.count } do
      c.destroy
    end
    assert_not c.decidable_by?(@admin)
  end

  test "une note payée SANS dépense (historique) se supprime par un admin" do
    c = claim(status: "paid")
    assert c.deletable_by?(@admin)
    assert_not c.deletable_by?(@user)
    assert_not c.destroy, "une note décidée exige un motif"
    c.deletion_reason = "Jamais remboursée"
    assert c.destroy
    assert_equal "Jamais remboursée", FinanceAuditEvent.for_record(c).find_by(action: "deleted").reason
  end

  test "une note liée à une dépense fige ses kilomètres et son tarif" do
    c = claim
    c.approve!(by: @admin)
    c.mark_paid!
    assert c.amount_locked?
    assert_not c.update(kilometers: 50)
    assert c.errors.of_kind?(:kilometers, :locked_by_expense)
    c.reload
    assert c.update(journey: "Trajet corrigé", period: "T1 2026")
  end

  test "refuser enregistre le décideur et le motif" do
    c = claim
    c.reject!(by: @admin, reason: "Trajet déjà remboursé")
    assert_equal "rejected", c.status
    assert_equal @admin, c.decided_by
    assert_equal "Trajet déjà remboursé", c.decision_reason
    assert c.decided_at.present?
  end
end
