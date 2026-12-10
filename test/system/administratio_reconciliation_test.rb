require "application_system_test_case"

# Administratio (finances) inc. 5 — rapprochement. Un clic sur une correspondance
# rapproche et solde la pièce. Rendu + capture PR.
class AdministratioReconciliationTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @caisse = CashAccount.caisse_for(@hub)
    # Deux pièces non réglées + deux mouvements bancaires de même montant.
    @hub.expenses.create!(name: "Honoraires comptable", supplier: "Fiduciaire Namur", amount_excl_vat_euros: "450", vat_rate: "0", status: "processing", payment_type: "bank_transfer", invoice_date: Date.current - 3)
    @hub.revenues.create!(name: "Subside Région wallonne", amount_excl_vat_euros: "5000", vat_rate: "0", status: "confirmed", payment_method: "bank_transfer", date: Date.current - 5)
    @caisse.transactions.create!(date: Date.current, amount_euros: "450", direction: "out", counterpart: "Fiduciaire Namur", memo: "Virement honoraires")
    @caisse.transactions.create!(date: Date.current, amount_euros: "5000", direction: "in", counterpart: "SPW", memo: "Subside")
  end

  test "les correspondances s'affichent et le rapprochement se fait en un clic" do
    sign_in_as @user
    visit administratio_reconciliation_path
    assert_selector "[data-testid=administratio-tab-reconciliation][aria-current=page]"
    assert_selector "[data-testid=reconcile-item]", count: 2
    # Deux volets : le premier mouvement est choisi, sa proposition dit sa date.
    assert_selector "[data-testid=reconcile-item][aria-current=true]", count: 1
    assert_selector "[data-testid=reconcile-suggestion]", minimum: 1
    assert_selector "[data-testid=reconcile-proposition-date]"
    screenshot_responsive("administratio-rapprochement")

    # Un clic sur la première correspondance → rapproché + pièce soldée.
    # (requestSubmit déterministe : le clic headless se perd sous charge.)
    # #1350 — un SEUL geste à effet sous la reprise, et le `first` est dedans :
    # Selenium résout la référence AVANT d'exécuter, donc un nœud périmé dit que
    # la soumission n'est pas partie — le rejeu ne peut pas la doubler.
    sur_le_noeud_vivant!("première correspondance de rapprochement") do
      page.execute_script("arguments[0].closest('form').requestSubmit()",
                          first("[data-testid=reconcile-suggestion]"))
    end
    assert_selector "[data-testid=reconcile-item]", count: 1
    visit administratio_reconciliation_path(vue: "rapproches")
    assert_selector "[data-testid=reconciled-row]"
  end

  test "le clavier : J passe au mouvement suivant, Entrée rapproche la meilleure" do
    sign_in_as @user
    visit administratio_reconciliation_path
    assert_selector "[data-testid=reconcile-item][aria-current=true]", text: "SPW"
    find("body").send_keys("j")
    assert_selector "[data-testid=reconcile-item][aria-current=true]", text: "Fiduciaire Namur"
    assert_selector "[data-testid=reconcile-detail]", text: "Honoraires comptable"
    assert_selector "[data-testid=reconcile-suggestion][data-rapprochement-target=meilleure]"
    find("body").send_keys(:enter)
    assert_selector "[data-testid=reconcile-item]", count: 1
  end

  test "progression, filtres et recherche plein-texte" do
    sign_in_as @user
    visit administratio_reconciliation_path
    # Jauge de progression avec les compteurs globaux.
    assert_selector "[data-testid=reconcile-progress]", text: "2"
    # Communication bancaire complète, dans la file et sur le mouvement choisi.
    assert_selector "[data-testid=reconcile-queue]", text: "Virement honoraires"
    # Filtre par sens : seules les entrées restent.
    select "Entrées", from: "direction"
    assert_selector "[data-testid=reconcile-item]", count: 1
    assert_text "SPW"
    assert_no_text "Fiduciaire Namur"
    # Recherche plein-texte sur le mémo.
    visit administratio_reconciliation_path(q: "honoraires")
    assert_selector "[data-testid=reconcile-item]", count: 1
    assert_text "Fiduciaire Namur"
    # Réinitialiser ramène tout (navigation déterministe : le clic headless se perd).
    reset = find("[data-testid=reconcile-filters-reset]")
    assert_equal "Réinitialiser", reset.text
    visit reset[:href]
    assert_selector "[data-testid=reconcile-item]", count: 2
  end

  test "la file met les prêts en tête et se pagine" do
    30.times do |i|
      @caisse.transactions.create!(date: Date.current - i, amount_euros: format("9%02d.13", i),
                                   direction: "out", counterpart: "Fournisseur #{i}", memo: "CODA #{i}")
    end
    sign_in_as @user
    visit administratio_reconciliation_path
    # 32 mouvements, 50 par page : les 2 prêts en un clic en tête de la file.
    assert_selector "[data-testid=reconcile-item]", count: 32
    assert_selector "[data-testid=reconcile-item][data-pret]", count: 2
    assert_equal %w[1 1], all("[data-testid=reconcile-item]").first(2).map { _1["data-pret"] }
    40.times do |i|
      @caisse.transactions.create!(date: Date.current - 40 - i, amount_euros: format("8%02d.13", i),
                                   direction: "out", counterpart: "Autre #{i}")
    end
    visit administratio_reconciliation_path
    assert_selector "[data-testid=reconcile-item]", count: 50
    assert_selector "[data-testid=pagination]"
    visit find("[data-testid=pagination] a[rel=next]")[:href]
    assert_selector "[data-testid=reconcile-item]", count: 22
  end

  test "le badge de la nav montre le nombre à rapprocher" do
    sign_in_as @user
    visit administratio_deadlines_path(ancienne: 1)
    assert_selector "[data-testid=reconcile-badge]", text: "2"
  end
end
