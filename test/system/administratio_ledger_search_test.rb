require "application_system_test_case"

# #403 — la recherche du GRAND LIVRE : contrepartie OU communication (mémo),
# insensible à la casse, combinable avec le filtre compte, préservée par la
# pagination, réinitialisable. Même ILIKE que le Rapprochement et l'API.
class AdministratioLedgerSearchTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.find_or_create_by!(user: @user, interface: "administratio", hub: @hub)

    @triodos = @hub.cash_accounts.create!(name: "Triodos", kind: "bank")
    @caisse = CashAccount.caisse_for(@hub)
    @triodos.transactions.create!(date: Date.current - 2, direction: "out", amount_cents: 14_937,
                                  counterpart: "Ferme du Bois", memo: "Facture broyat mars")
    @triodos.transactions.create!(date: Date.current - 1, direction: "in", amount_cents: 35_000,
                                  counterpart: "Commune d'Yvoir", memo: "Subside haies")
    @caisse.transactions.create!(date: Date.current, direction: "out", amount_cents: 2_150,
                                 counterpart: "Ferme du Bois", memo: "Paille en direct")
  end

  test "la recherche filtre sur contrepartie OU mémo, se combine au compte, et se réinitialise" do
    sign_in_as @user
    visit administratio_transactions_path
    assert_selector "[data-testid=movement-row]", count: 3

    # Recherche par CONTREPARTIE (insensible à la casse) — 2 des 3 mouvements.
    js_fill "q", "ferme du bois"
    js_submit "[data-testid=ledger-search-submit]"
    assert_selector "[data-testid=movement-row]", count: 2, wait: ATTENTE_SERVEUR
    assert_text "Facture broyat mars"
    assert_no_text "Subside haies"

    # Recherche par MÉMO.
    js_fill "q", "subside"
    js_submit "[data-testid=ledger-search-submit]"
    assert_selector "[data-testid=movement-row]", count: 1, wait: ATTENTE_SERVEUR
    assert_text "Commune d'Yvoir"

    # Combinaison avec le filtre compte : la liste des comptes PRÉSERVE la recherche
    # (2026-11-01 : tableau « façon Airtable », filtre en pastille-liste).
    js_fill "q", "ferme"
    js_submit "[data-testid=ledger-search-submit]"
    assert_selector "[data-testid=movement-row]", count: 2, wait: ATTENTE_SERVEUR
    find("[data-testid=account-filter]").select("Triodos")
    assert_selector "[data-testid=movement-row]", count: 1, wait: ATTENTE_SERVEUR
    assert_text "Facture broyat mars"
    assert_no_text "Paille en direct"
    # Et le champ garde le terme (hidden + rendu).
    assert_selector "[data-testid=ledger-search][value='ferme']"

    # Effacer les filtres : retour à tout le grand livre.
    find("[data-testid=finance-filters-reset]").click
    assert_selector "[data-testid=movement-row]", count: 3, wait: ATTENTE_SERVEUR

    screenshot_responsive "administratio-ledger-search"
  end
end
