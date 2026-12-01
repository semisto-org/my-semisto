require "test_helper"

# 2026-10-21 (Michael) — Administratif › Fournisseurs : le répertoire, la page
# d'un fournisseur (contact ou nom tapé), et le nom cliquable dans les listes.
class AdministratioFournisseursTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @notion = @hub.contacts.create!(kind: "organisation", organisation_name: "Notion Labs")
  end

  def depense(nom, supplier: "", contact: nil, euros: 100, status: "paid", date: Date.new(2026, 3, 10), vat: "21")
    @hub.expenses.create!(name: nom, supplier: supplier, supplier_contact: contact, amount_excl_vat_euros: euros.to_s,
                          vat_rate: vat, status: status, payment_type: "bank_transfer", invoice_date: date)
  end

  def recette(nom, contact:, euros: 50, date: Date.new(2026, 4, 2), status: "received")
    @hub.revenues.create!(name: nom, contact: contact, amount_excl_vat_euros: euros.to_s, vat_rate: "0", status: status, date: date)
  end

  test "la page d'un contact rassemble ses dépenses (par contact ET par nom tapé) et ses recettes" do
    depense("Abonnement mars", contact: @notion)
    depense("Abonnement 2025", supplier: "notion labs ", date: Date.new(2025, 6, 1))
    depense("Autre chose", supplier: "Google")
    recette("Remboursement", contact: @notion)

    get administratio_fournisseur_path(@notion, exercice: "tous") # tous les exercices (2026-10-22)
    assert_response :success
    assert_select "h1", text: "Notion Labs"
    assert_select "[data-testid=fournisseur-role]", text: "Fournisseur et client"
    assert_select "[data-testid=fournisseur-depenses] [data-testid=expense-row]", count: 2
    assert_select "[data-testid=fournisseur-recettes] [data-testid=revenue-row]", count: 1
    assert_no_match "Autre chose", response.body
    assert_select "[data-testid=kpi-fournisseur-depenses]", text: "242,00 €"
    assert_select "[data-testid=fournisseur-periode-ligne]", count: 2 # 2026 et 2025
  end

  test "l'année choisie restreint les chiffres et passe au détail par trimestre" do
    depense("Mars", contact: @notion)
    depense("2025", contact: @notion, date: Date.new(2025, 6, 1))
    get administratio_fournisseur_path(@notion, annee: 2026)
    assert_select "[data-testid=fournisseur-depenses] [data-testid=expense-row]", count: 1
    assert_select "h2", text: "Par trimestre (2026)"
    assert_select "[data-testid=fournisseur-periode-ligne]", count: 1, text: /T1/
  end

  test "à payer compte toutes les périodes ; les pièces sans justificatif se comptent" do
    depense("Ancienne facture", contact: @notion, status: "ready_for_payment", date: Date.new(2024, 1, 5), vat: "0")
    get administratio_fournisseur_path(@notion, annee: 2026)
    assert_select "[data-testid=kpi-fournisseur-a-payer]", text: "100,00 €"
    assert_select "[data-testid=kpi-fournisseur-justificatifs]", text: "1"
  end

  test "un nom tapé sans contact a sa page ; un nom qui désigne un contact y renvoie" do
    depense("Billet", supplier: "SNCB")
    get par_nom_administratio_fournisseurs_path(nom: "sncb")
    assert_response :success
    assert_select "[data-testid=fournisseur-sans-fiche]"
    assert_select "[data-testid=fournisseur-depenses] [data-testid=expense-row]", count: 1

    get par_nom_administratio_fournisseurs_path(nom: "Notion Labs")
    assert_redirected_to administratio_fournisseur_path(@notion)
  end

  test "les mouvements à son nom qui attendent une pièce sont proposés au rapprochement" do
    compte = @hub.cash_accounts.create!(name: "Triodos", kind: "bank")
    compte.transactions.create!(date: Date.new(2026, 3, 11), amount_cents: -12_100, counterpart: "NOTION LABS, INC.", source: "manual", status: "unmatched")
    compte.transactions.create!(date: Date.new(2026, 3, 11), amount_cents: -500, counterpart: "Boulangerie", source: "manual", status: "unmatched")
    depense("Mars", contact: @notion)
    get administratio_fournisseur_path(@notion)
    assert_select "[data-testid=fournisseur-mouvements-a-rapprocher] [data-testid=fournisseur-mouvement]", count: 1
  end

  test "le répertoire regroupe contact et nom tapé, le plus lourd en tête" do
    depense("A", contact: @notion, euros: 10, vat: "0")
    depense("B", supplier: "Notion Labs", euros: 10, vat: "0")
    depense("C", supplier: "Google", euros: 5, vat: "0")
    get administratio_fournisseurs_path
    assert_response :success
    assert_select "[data-testid=fournisseur-row]", count: 2
    assert_select "[data-testid=fournisseur-row]:first-child", text: /Notion Labs.*20,00 €/m
    get administratio_fournisseurs_path(q: "goog")
    assert_select "[data-testid=fournisseur-row]", count: 1
  end

  # 2026-11-01 (Michael) — montants HTVA, tri par colonne, filtre multi-rôles.
  test "le répertoire montre les montants HTVA et se trie par colonne" do
    depense("Grosse", contact: @notion, euros: 100) # 121 TTC
    depense("Petite", supplier: "Google", euros: 30, status: "ready_for_payment", date: Date.new(2026, 5, 1))
    recette("Vente", contact: @hub.contacts.create!(kind: "person", first_name: "Ana", last_name: "Client"), euros: 60, date: Date.new(2026, 6, 1))
    get administratio_fournisseurs_path(exercice: "tous", annee: "")
    assert_select "[data-testid=fournisseur-row]:first-child [data-testid=fournisseur-depenses-ht]", text: "100,00 €"
    assert_select "[data-testid=fournisseurs-resume]", text: /130,00 €.*60,00 €.*HTVA/m

    noms = ->() { css_select("[data-testid=fournisseur-open]").map { _1.text.strip } }
    get administratio_fournisseurs_path(annee: "", tri: "depenses", sens: "asc")
    assert_equal [ "Ana Client", "Google", "Notion Labs" ], noms.call # 0, 30, 100 HTVA
    get administratio_fournisseurs_path(annee: "", tri: "recettes")
    assert_equal "Ana Client", noms.call.first
    get administratio_fournisseurs_path(annee: "", tri: "a_payer")
    assert_equal "Google", noms.call.first
    get administratio_fournisseurs_path(annee: "", tri: "derniere")
    assert_equal [ "Ana Client", "Google", "Notion Labs" ], noms.call
    assert_select "[data-testid=fournisseurs-tri-derniere][aria-sort=descending]"
    assert_select "a[data-testid=fournisseurs-tri-derniere][href*='sens=asc']"
  end

  test "le filtre rôles accepte plusieurs rôles à la fois" do
    depense("Achat", supplier: "Google")
    recette("Vente", contact: @hub.contacts.create!(kind: "person", first_name: "Ana", last_name: "Client"))
    depense("Abonnement", contact: @notion)
    recette("Remboursement", contact: @notion)
    get administratio_fournisseurs_path(annee: "", roles: [ "client" ])
    assert_select "[data-testid=fournisseur-row]", count: 1, text: /Ana Client/
    get administratio_fournisseurs_path(annee: "", roles: [ "client", "les_deux" ])
    assert_select "[data-testid=fournisseur-row]", count: 2
    assert_select "input[data-testid=fournisseurs-role-les_deux][checked]"
    get administratio_fournisseurs_path(annee: "", roles: [ "inconnu" ])
    assert_select "[data-testid=fournisseur-row]", count: 3
  end

  test "membre cotisant et portefeuille Semos, lus pour chaque contact" do
    membre = members(:one_member)
    ana = @hub.contacts.create!(kind: "person", first_name: "Ana", last_name: "Membre", email: " #{membre.email.upcase} ")
    recette("Cotisation", contact: ana)
    depense("Abonnement", contact: @notion)
    adhesion = @hub.member_enrollments.find_by(member: membre) || @hub.member_enrollments.create!(member: membre, status: "active")
    adhesion.membership_fees.create!(hub: @hub, starts_on: Date.current - 30, ends_on: Date.current + 300, amount_cents: 2000, source: "paid_manual", status: "paid")
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 1, 1)))
    portefeuille = SemosAccount.wallet_of(membre) || SemosAccount.create!(hub: @hub, kind: "member", member: membre)
    Semos::Ledger.post!(debit: SemosAccount.system!(@hub, :emission), credit: portefeuille, amount_cents: 750, kind: "volunteer_grant")

    get administratio_fournisseurs_path(annee: "")
    ligne_ana = css_select("[data-testid=fournisseur-row]").find { _1.text.include?("Ana Membre") }
    assert_includes ligne_ana.at_css("[data-testid=fournisseur-membre]").text, "Oui"
    assert_includes ligne_ana.at_css("[data-testid=fournisseur-semos]").text, "7,5 Semos"
    ligne_notion = css_select("[data-testid=fournisseur-row]").find { _1.text.include?("Notion Labs") }
    assert_equal "—", ligne_notion.at_css("[data-testid=fournisseur-membre]").text.strip
    assert_equal "—", ligne_notion.at_css("[data-testid=fournisseur-semos]").text.strip

    adhesion.membership_fees.update_all(ends_on: Date.current - 1)
    get administratio_fournisseurs_path(annee: "")
    ligne_ana = css_select("[data-testid=fournisseur-row]").find { _1.text.include?("Ana Membre") }
    assert_includes ligne_ana.at_css("[data-testid=fournisseur-membre]").text, "Échue"
  end

  test "le nom du fournisseur est cliquable dans les listes Dépenses et Recettes" do
    depense("Facture", supplier: "Google")
    depense("Abonnement", contact: @notion)
    recette("Vente", contact: @notion)
    get administratio_expenses_path
    assert_select "a[data-testid=expense-supplier-link][href=?]", par_nom_administratio_fournisseurs_path(nom: "Google")
    assert_select "a[data-testid=expense-supplier-link][href=?]", administratio_fournisseur_path(@notion)
    get administratio_revenues_path
    assert_select "a[data-testid=revenue-client-link][href=?]", administratio_fournisseur_path(@notion)
  end

  test "un contact d'un autre hub reste introuvable" do
    autre = Hub.where.not(id: @hub.id).first.contacts.create!(kind: "organisation", organisation_name: "Ailleurs")
    get administratio_fournisseur_path(autre)
    assert_response :not_found
  end

  test "sur sa page, la colonne Fournisseur disparaît, y compris après une édition en ligne" do
    ex = depense("Abonnement", contact: @notion)
    get administratio_fournisseur_path(@notion)
    assert_select "[data-testid=fournisseur-depenses] [data-testid=expense-supplier-link]", false
    assert_select "[data-testid=fournisseur-depenses] input[name=sans_fournisseur]"
    patch champ_administratio_expense_path(ex), params: { field: "category", value: "Logiciels", sans_fournisseur: "1" }, as: :turbo_stream
    assert_response :success
    assert_no_match "expense-supplier-link", response.body
  end
end
