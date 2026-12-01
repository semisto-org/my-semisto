require "test_helper"

# 2026-10-21 — l'édition EN LIGNE des listes Dépenses / Recettes : un champ de la
# liste blanche à la fois, par `update!` (validations, journal, verrou
# d'exercice), et la réponse ne remplace que la rangée.
class AdministratioEditionEnLigneTest < ActionDispatch::IntegrationTest
  STREAM = { "Accept" => "text/vnd.turbo-stream.html, text/html" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
    @nursery = @hub.poles.create!(label: "Pépinière", canonical_key: "nursery", position: 1, enabled: true)
    @semisto = structures(:semisto_asbl)
  end

  def depense(**attrs)
    @hub.expenses.create!({ name: "Achat", amount_excl_vat_euros: "10", vat_rate: "0", status: "processing",
                            payment_type: "bank_transfer", invoice_date: Date.current, structure: @semisto }.merge(attrs))
  end

  def recette(**attrs)
    @hub.revenues.create!({ name: "Formation", amount_excl_vat_euros: "10", vat_rate: "0", status: "confirmed",
                            payment_method: "bank_transfer", date: Date.current, structure: @semisto }.merge(attrs))
  end

  test "la liste rend les cellules éditables" do
    depense
    get administratio_expenses_path
    %w[category poles status payment-date].each { |c| assert_select "[data-testid=expense-cell-#{c}][data-controller~=cellule]" }
    assert_select "datalist#expense-category-options"
  end

  test "dépense : catégorie, statut, date de paiement et pôles s'enregistrent, la rangée seule revient" do
    ex = depense
    patch champ_administratio_expense_path(ex), params: { field: "category", value: " Matériel " }, headers: STREAM
    assert_response :success
    assert_equal "Matériel", ex.reload.category
    assert_match %(<turbo-stream action="replace" target="rangee_expense_#{ex.id}">), response.body
    assert_select "[data-testid=cellule-enregistree]", count: 1
    assert ex.journal_events.any? { |e| e.action == "updated" }
    patch champ_administratio_expense_path(ex), params: { field: "category", value: "" }, headers: STREAM
    assert_equal "", ex.reload.category # vider une catégorie se peut

    patch champ_administratio_expense_path(ex), params: { field: "status", value: "paid" }, headers: STREAM
    patch champ_administratio_expense_path(ex), params: { field: "payment_date", value: "2026-10-15" }, headers: STREAM
    patch champ_administratio_expense_path(ex), params: { field: "pole_ids", value: [ "", @academy.id, @nursery.id ] }, headers: STREAM
    ex.reload
    assert_equal [ "paid", Date.new(2026, 10, 15) ], [ ex.status, ex.payment_date ]
    assert_equal [ @academy.id, @nursery.id ].sort, ex.poles.map(&:id).sort

    patch champ_administratio_expense_path(ex), params: { field: "pole_ids", value: [ "" ] }, headers: STREAM
    assert_empty ex.reload.poles # tout décocher vide la liste
  end

  test "recette : pôle (et Sans pôle), date d'encaissement, et la rangée courante le reste" do
    rev = recette
    patch champ_administratio_revenue_path(rev), params: { field: "pole_id", value: @academy.id, courante: "1" }, headers: STREAM
    assert_equal @academy, rev.reload.pole
    assert_select "tr#rangee_revenue_#{rev.id}[aria-current=true]"
    assert_select "tr[data-pole-liseret]"
    patch champ_administratio_revenue_path(rev), params: { field: "pole_id", value: "" }, headers: STREAM
    assert_nil rev.reload.pole_id
    patch champ_administratio_revenue_path(rev), params: { field: "received_at", value: "2026-10-02" }, headers: STREAM
    assert_equal Date.new(2026, 10, 2), rev.reload.received_at
  end

  test "un champ hors liste blanche est refusé, un statut inconnu revient en erreur dans la cellule" do
    rev = recette
    patch champ_administratio_revenue_path(rev), params: { field: "amount_excl_vat_cents", value: "1" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_equal 1000, rev.reload.amount_excl_vat_cents
    patch champ_administratio_revenue_path(rev), params: { field: "status", value: "n_importe_quoi" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_equal "confirmed", rev.reload.status
    assert_select "[data-testid=revenue-cell-status][data-cellule-erreur]"
    assert_select "[data-testid=cellule-erreur]"
  end

  test "exercice clôturé : la catégorie est verrouillée d'emblée, le statut reste libre" do
    ex = depense(invoice_date: Date.new(2025, 6, 1))
    year = @hub.fiscal_years.create!(structure: @semisto, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    year.update_columns(status: "closed")
    get administratio_expenses_path(exercice: 2025) # la pièce est de l'exercice 2025 (2026-10-22)
    assert_select "[data-testid=expense-cell-category][data-verrouillee=true]"
    assert_select "[data-testid=expense-cell-status][data-controller~=cellule]"
    patch champ_administratio_expense_path(ex), params: { field: "category", value: "Autre" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_equal "", ex.reload.category
  end

  test "une pièce d'un autre hub reste introuvable" do
    other = hubs(:catalunya).expenses.create!(name: "Autre", amount_excl_vat_euros: "1", vat_rate: "0", payment_type: "bank_transfer")
    patch champ_administratio_expense_path(other), params: { field: "category", value: "X" }, headers: STREAM
    assert_response :not_found
  end

  # 2026-11-01 (Michael) : le client d'une recette, le fournisseur d'une dépense.
  test "recette : le client se choisit parmi les contacts du hub, et se détache" do
    rev = recette
    client = @hub.contacts.create!(kind: "organisation", organisation_name: "Commune d'Yvoir")
    get administratio_revenues_path
    assert_select "[data-testid=revenue-cell-contact][data-controller~=cellule] [data-controller~=contact-picker]"
    patch champ_administratio_revenue_path(rev), params: { field: "contact_id", value: client.id }, headers: STREAM
    assert_response :success
    assert_equal client, rev.reload.contact
    assert_select "[data-testid=revenue-client-name]", text: "Commune d'Yvoir"
    patch champ_administratio_revenue_path(rev), params: { field: "contact_id", value: "" }, headers: STREAM
    assert_nil rev.reload.contact_id
  end

  test "dépense : le fournisseur choisi devient aussi son nom affiché" do
    ex = depense(supplier: "Ancien nom")
    fournisseur = @hub.contacts.create!(kind: "organisation", organisation_name: "Pépinière Delbard")
    patch champ_administratio_expense_path(ex), params: { field: "supplier_contact_id", value: fournisseur.id }, headers: STREAM
    assert_response :success
    ex.reload
    assert_equal [ fournisseur, "Pépinière Delbard" ], [ ex.supplier_contact, ex.supplier ]
    assert_select "[data-testid=expense-supplier-name]", text: "Pépinière Delbard"
  end

  test "le contact d'un autre hub est introuvable ; exercice clôturé : le client est verrouillé" do
    rev = recette(date: Date.new(2025, 6, 1))
    etranger = hubs(:catalunya).contacts.create!(kind: "organisation", organisation_name: "Ailleurs")
    patch champ_administratio_revenue_path(rev), params: { field: "contact_id", value: etranger.id }, headers: STREAM
    assert_response :not_found
    assert_nil rev.reload.contact_id

    year = @hub.fiscal_years.create!(structure: @semisto, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    year.update_columns(status: "closed")
    get administratio_revenues_path(exercice: 2025)
    assert_select "[data-testid=revenue-cell-contact][data-verrouillee=true]"
    client = @hub.contacts.create!(kind: "organisation", organisation_name: "Client")
    patch champ_administratio_revenue_path(rev), params: { field: "contact_id", value: client.id }, headers: STREAM
    assert_response :unprocessable_entity
    assert_nil rev.reload.contact_id
  end

  test "le libellé porte son infobulle" do
    depense(name: "Un très long libellé de dépense")
    get administratio_expenses_path
    assert_select "[data-testid=expense-name][data-controller~=infobulle]"
  end
end
