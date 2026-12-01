require "application_system_test_case"

# Issue #372 — notes de frais kilométriques. Rendu réel (liste, formulaire, détail
# avec les actions d'admin) + capture PR.
class AdministratioMileageClaimsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one) # admin du hub
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)

    @hub.mileage_claims.create!(user: users(:two), kilometers: 340, period: "01-03/2026",
                                journey: "Yvoir → Namur, chantier jardin-forêt")
    paid = @hub.mileage_claims.create!(user: @user, kilometers: 120, period: "10-12/2025",
                                       journey: "Yvoir → Bruxelles, AG")
    paid.approve!(by: @user)
    paid.mark_paid!(on: Date.current - 10)
    @hub.mileage_claims.create!(user: users(:two), kilometers: 55, period: "04-06/2026")
                       .reject!(by: @user, reason: "Trajet déjà remboursé en avril")
  end

  test "la liste rend les statuts, le total et l'onglet actif" do
    sign_in_as @user
    visit administratio_mileage_claims_path

    assert_selector "[data-testid=mileage-claims-table]"
    assert_selector "[data-testid=administratio-tab-mileage_claims][aria-current=page]"
    assert_selector "[data-testid=mileage-claim-row]", count: 3
    assert_text "À valider"
    assert_text "Payée"
    assert_selector "[data-testid=mileage-total]"
    screenshot_responsive("administratio-frais-km-liste")
  end

  # #749 — la saisie manuelle a DISPARU : les notes naissent du job mensuel, à
  # partir des kilomètres des feuilles de temps. L'écran doit le DIRE, sinon on
  # cherche un bouton « Nouvelle note » qui n'existe plus.
  test "la liste annonce la génération automatique et n'offre plus de saisie manuelle" do
    sign_in_as @user
    visit administratio_mileage_claims_path

    assert_text I18n.t("administratio.mileage_claims.auto_notice")
    assert_no_selector "a[href$='/mileage_claims/new']"
  end

  test "le détail montre le calcul et les actions d'un admin" do
    claim = @hub.mileage_claims.find_by(period: "01-03/2026")
    sign_in_as @user
    visit administratio_mileage_claim_path(claim)

    assert_text claim.reference
    assert_text "340 km × 0,42 €"
    assert_selector "[data-testid=mileage-amount]", text: "142,80 €"
    assert_selector "[data-testid=approve-claim]"
    screenshot_responsive("administratio-frais-km-detail")

    click_button I18n.t("administratio.mileage_claims.approve")
    assert_text I18n.t("administratio.mileage_claims.status_label.approved")
    assert_selector "[data-testid=pay-claim]"
  end

  # Reprise Notion (2026-10-20) — une note historique d'une personne sans compte,
  # aux km décimaux, garde le détail de ses trajets.
  test "une note reprise de Notion montre le demandeur externe, les km décimaux et les trajets" do
    note = @hub.mileage_claims.create!(
      sequence_number: 23, external_requester_name: "Salomé Moreels", kilometers: BigDecimal("95.5"), rate_cents: 42,
      period: "11/2024 à 03/2025", status: "paid", paid_on: Date.new(2025, 4, 23),
      journey: "- 15.03.2025 Formation taille (Chaumont-Gistoux) 30 km\n- 19.03.2025 Formation greffe (Vaux-sur-Sûre) 65,5 km\n\nRéf. Tally : tAlLy01"
    )
    sign_in_as @user
    visit administratio_mileage_claim_path(note)

    assert_text "Salomé Moreels"
    assert_text "95,5 km"
    assert_text "40,11"
    assert_text "Formation greffe (Vaux-sur-Sûre)"
    screenshot_responsive("administratio-frais-km-reprise-notion")

    visit administratio_mileage_claims_path
    assert_selector "[data-testid=mileage-claim-row]", text: "Salomé Moreels"
    screenshot_responsive("administratio-frais-km-liste-reprise")
  end

  # 2026-10-20 — corriger une note depuis l'écran : virgule décimale, tarif en
  # euros, montant recalculé ; un admin supprime une note sans dépense.
  test "un admin corrige une note et le montant se recalcule" do
    note = @hub.mileage_claims.create!(
      sequence_number: 9, user: @user, kilometers: 806, rate_cents: 43, period: "2024", status: "paid",
      journey: "Trajets 2024"
    )
    sign_in_as @user
    visit administratio_mileage_claim_path(note)
    assert_selector "[data-testid=delete-claim]"
    click_on "Modifier"

    fill_in "mileage_claim[kilometers]", with: "800,5"
    fill_in "mileage_claim[journey]", with: "Trajets 2024 — Yvoir → Namur, Yvoir → Liège"
    screenshot_responsive("administratio-frais-km-modifier")
    click_on "Enregistrer"

    assert_text "Note de frais mise à jour."
    assert_text "800,5 km"
    assert_text "344,22"
    assert_text "Yvoir → Liège"
    assert_selector "[data-testid=piece-journal-event][data-action-name=updated]"
    screenshot_responsive("administratio-frais-km-modifiee")

    find("[data-testid=delete-claim]").click
    fill_in "deletion_reason", with: "Jamais remboursée (2024)"
    accept_confirm { find("[data-testid=claim-deletion-submit]").click }
    assert_text "Note de frais retirée."
    assert_not MileageClaim.exists?(note.id)
  end
end
