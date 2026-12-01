require "test_helper"

# Issue #372 — les notes de frais kilométriques dans Administratio : soumission par
# un membre, cloisonnement (un membre ne voit QUE les siennes), décision par un
# admin, paiement → Expense rapprochable, isolation inter-hubs.
class AdministratioMileageClaimsTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)  # admin du hub
    @member = users(:two) # membre simple du hub
    InterfaceGrant.create!(user: @admin, interface: "administratio", hub: @hub)
    InterfaceGrant.create!(user: @member, interface: "administratio", hub: @hub)
  end

  def enter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def claim_for(user, kilometers: 100)
    @hub.mileage_claims.create!(user: user, kilometers: kilometers, period: "01-03/2026")
  end

  # #749 — la SOUMISSION MANUELLE a disparu (décision Michael du 2026-08-19,
  # « timesheet seulement »). Ce que ce test tenait — « le montant se dérive du
  # tarif du hub » — reste vrai et vaut d'être tenu ; c'est la porte d'entrée qui
  # change. Il éprouve donc la dérivation sur une note créée directement, et
  # AJOUTE la preuve que la porte manuelle est bien fermée.
  test "le montant se dérive du tarif du hub, et on ne soumet plus de note à la main" do
    claim = @hub.mileage_claims.create!(user: @member, kilometers: 250, period: "04-06/2026",
                                        journey: "Yvoir → Namur, chantier")
    assert_equal @member, claim.user
    assert_equal "submitted", claim.status
    assert_equal 42, claim.rate_cents
    assert_equal 10_500, claim.amount_cents

    enter(@member)
    assert_no_difference -> { @hub.mileage_claims.count } do
      post administratio_mileage_claims_path, params: { mileage_claim: { kilometers: "99", period: "07/2026" } }
    end
    assert_response :not_found
  end

  test "la liste rend l'en-tête et ne montre à un membre que SES notes" do
    mine = claim_for(@member)
    others = claim_for(@admin)

    enter(@member)
    get administratio_mileage_claims_path
    assert_response :success
    assert_select "h1", text: I18n.t("administratio.mileage_claims.title")
    assert_select "[data-testid=mileage-claim-row]", count: 1
    assert_match mine.reference, response.body
    assert_no_match(/#{others.reference}\b/, response.body)
  end

  test "la note d'un autre membre est INTROUVABLE (404), pas juste masquée" do
    others = claim_for(@admin)
    enter(@member)
    get administratio_mileage_claim_path(others)
    assert_response :not_found
  end

  test "un admin voit toutes les notes du hub" do
    claim_for(@member)
    claim_for(@admin)
    enter(@admin)
    get administratio_mileage_claims_path
    assert_response :success
    assert_select "[data-testid=mileage-claim-row]", count: 2
  end

  # 2026-11-01 (Michael) — tableau « façon Airtable » : plus de pagination, toutes
  # les notes du filtre, les plus anciennes comprises.
  test "toutes les notes s'affichent, sans pagination" do
    oldest = claim_for(@member)
    oldest.update_columns(created_at: 2.years.ago)
    Administratio::BaseController::PER_PAGE.times { claim_for(@member) }
    enter(@admin)

    get administratio_mileage_claims_path(exercice: "tous")
    assert_select "[data-testid=mileage-claim-row]", count: Administratio::BaseController::PER_PAGE + 1
    assert_select "[data-testid=pagination]", count: 0
    assert_select "[data-testid=mileage-claim-reference]", text: oldest.reference
  end

  test "un admin approuve la note d'un membre ; un membre ne décide de rien" do
    claim = claim_for(@member)

    enter(@member)
    post approve_administratio_mileage_claim_path(claim)
    assert_equal "submitted", claim.reload.status, "un membre simple ne décide pas"

    enter(@admin)
    post approve_administratio_mileage_claim_path(claim)
    assert_equal "approved", claim.reload.status
    assert_equal @admin, claim.decided_by
  end

  test "refuser enregistre le motif" do
    claim = claim_for(@member)
    enter(@admin)
    post reject_administratio_mileage_claim_path(claim), params: { decision_reason: "Période déjà remboursée" }
    assert_equal "rejected", claim.reload.status
    assert_equal "Période déjà remboursée", claim.decision_reason
  end

  test "parcours complet : soumettre → approuver → payer → Expense candidate au rapprochement" do
    claim = claim_for(@member, kilometers: 200) # 200 × 0,42 € = 84,00 €
    enter(@admin)
    post approve_administratio_mileage_claim_path(claim)

    assert_difference -> { @hub.expenses.count }, 1 do
      post pay_administratio_mileage_claim_path(claim), params: { paid_on: "2026-05-02" }
    end
    assert_response :redirect

    claim.reload
    assert_equal "paid", claim.status
    expense = claim.expense
    assert_equal 8_400, expense.total_incl_vat_cents
    assert_equal "reimbursement", expense.payment_type

    # Le virement bancaire de 84 € doit proposer CETTE dépense — aucun code de
    # rapprochement nouveau n'a été écrit, on réutilise la mécanique existante.
    account = CashAccount.caisse_for(@hub)
    tx = account.transactions.create!(amount_cents: -8_400, currency: "EUR", date: Date.new(2026, 5, 2),
                                      counterpart: @member.display_name, memo: "Virement KM",
                                      source: "manual", status: "unmatched")
    assert_includes tx.reconciliation_candidates, expense
  end

  test "l'auteur retire sa note à valider ; un admin supprime une note sans dépense" do
    claim = claim_for(@member)
    enter(@member)
    assert_difference -> { @hub.mileage_claims.count }, -1 do
      delete administratio_mileage_claim_path(claim)
    end

    other = claim_for(@member)
    other.approve!(by: @admin)
    enter(@member)
    assert_no_difference -> { @hub.mileage_claims.count } do
      delete administratio_mileage_claim_path(other)
    end

    enter(@admin)
    assert_no_difference -> { @hub.mileage_claims.count } do
      delete administratio_mileage_claim_path(other) # sans motif : refusé
    end
    assert_difference -> { @hub.mileage_claims.count }, -1 do
      delete administratio_mileage_claim_path(other), params: { deletion_reason: "Doublon" }
    end
  end

  test "un admin corrige une note : virgule décimale, tarif en euros, montant recalculé" do
    claim = claim_for(@member)
    enter(@admin)
    get edit_administratio_mileage_claim_path(claim)
    assert_response :success

    patch administratio_mileage_claim_path(claim),
          params: { mileage_claim: { kilometers: "95,5", rate_euros: "0,40", period: "Mars 2026", journey: "Yvoir → Namur" } }
    assert_redirected_to administratio_mileage_claim_path(claim)
    claim.reload
    assert_equal 95.5, claim.kilometers.to_f
    assert_equal 40, claim.rate_cents
    assert_equal 3_820, claim.amount_cents
    assert_equal "Mars 2026", claim.period

    event = FinanceAuditEvent.for_piece(claim).where(action: "updated").sole
    assert_equal [ 100, 95.5 ], event.changeset["kilometers"].map(&:to_f)
    get administratio_mileage_claim_path(claim)
    assert_select "[data-testid=piece-journal-event]", minimum: 2
  end

  test "une note liée à une dépense garde ses kilomètres ; le trajet reste corrigeable" do
    claim = claim_for(@member)
    claim.approve!(by: @admin)
    claim.mark_paid!
    enter(@admin)

    patch administratio_mileage_claim_path(claim), params: { mileage_claim: { kilometers: "10" } }
    assert_response :unprocessable_content
    assert_equal 100, claim.reload.kilometers.to_i

    patch administratio_mileage_claim_path(claim), params: { mileage_claim: { journey: "Corrigé" } }
    assert_equal "Corrigé", claim.reload.journey
  end

  test "un membre ne corrige pas une note déjà décidée" do
    claim = claim_for(@member)
    claim.approve!(by: @admin)
    enter(@member)
    get edit_administratio_mileage_claim_path(claim)
    assert_redirected_to administratio_mileage_claim_path(claim)
    patch administratio_mileage_claim_path(claim), params: { mileage_claim: { period: "x" } }
    assert_equal "01-03/2026", claim.reload.period
  end

  test "une note payée n'est pas supprimable" do
    claim = claim_for(@member)
    claim.approve!(by: @admin)
    claim.mark_paid!

    enter(@member)
    assert_no_difference -> { @hub.mileage_claims.count } do
      delete administratio_mileage_claim_path(claim)
    end
    assert flash[:alert].present?
  end

  test "une note d'un autre hub est introuvable (isolation stricte)" do
    other = hubs(:catalunya).mileage_claims.create!(user: @admin, kilometers: 10, period: "2026")
    enter(@admin)
    get administratio_mileage_claim_path(other)
    assert_response :not_found
  end

  test "le tarif kilométrique du hub s'édite dans les réglages fiscaux" do
    enter(@admin)
    patch hub_settings_fiscality_path, params: { hub: { vat_rates_text: "0, 6, 21", mileage_rate_euros: "0,45" } }
    assert_response :redirect
    assert_equal 45, @hub.reload.mileage_rate_cents
  end
end
