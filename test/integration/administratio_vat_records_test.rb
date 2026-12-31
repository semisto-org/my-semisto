require "test_helper"

# 2026-10-21 : les pièces du trimestre se corrigent depuis la page TVA, un champ à la fois ;
# les grilles se recalculent dans la réponse. La PAGE (`tva#show`, ses trois onglets, ses manques, son
# filtre « À corriger ») est celle de l'écran React : elle est lue par `GET /my/administration/vat`
# (`api_my_administration_vat_test.rb`). Ici, le geste v1 (`PATCH …/field`, réponse en Turbo Stream) qui
# reste servi, et la liste blanche partagée avec l'API (`Administratio::VatRecordsWriting`).
class AdministratioVatRecordsTest < ActionDispatch::IntegrationTest
  STREAM = { "Accept" => "text/vnd.turbo-stream.html, text/html" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @structure = structures(:semisto_asbl)
    @academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
    @ctx = { quarter: "2026-T3", structure_id: @structure.id }
  end

  def depense(**attrs)
    @hub.expenses.create!({ name: "Hébergement", amount_excl_vat_euros: "100", vat_rate: "21", status: "paid",
                            payment_type: "bank_transfer", invoice_date: Date.new(2026, 8, 3), structure: @structure }.merge(attrs))
  end

  def recette(**attrs)
    @hub.revenues.create!({ name: "Formation", amount_excl_vat_euros: "200", vat_rate: "21", status: "received",
                            payment_method: "bank_transfer", date: Date.new(2026, 8, 10), structure: @structure }.merge(attrs))
  end

  def champ(kind, record, field, value, **extra)
    patch administratio_tva_piece_champ_path(@ctx.merge(kind: kind, id: record.id)), params: { field: field, value: value, **extra }, headers: STREAM
  end

  # 2026-10-22 — facture Technologue : une pièce belge sans TVA, autoliquidée.
  test "une pièce belge sans TVA s'autoliquide depuis la page TVA (cocontractant, grille 87)" do
    ex = depense(name: "Technologue", vat_rate: "0", supplier: "Technologue SARL")
    champ("expense", ex, "eu_vat_rate", "21")
    assert_response :success
    assert_equal 2100, ex.reload.eu_vat_cents
    assert_select "[data-testid=tva-grid-87]", text: /100,00/
    assert_select "[data-testid=tva-grid-56]", text: /21,00/
  end

  test "autoliquidation, zone, nature et taux se corrigent, la rangée et les grilles reviennent recalculées" do
    ex = depense(name: "Anthropic", billing_zone: "extra_eu", vat_rate: "0", supplier: "Anthropic")
    champ("expense", ex, "eu_vat_rate", "21")
    assert_response :success
    assert_equal "21", ex.reload.eu_vat_rate
    assert_equal 2100, ex.eu_vat_cents
    assert_match %(<turbo-stream action="replace" target="tva_expense_#{ex.id}">), response.body
    assert_match %(target="tva-grilles"), response.body
    assert_match %(target="tva-synthese"), response.body
    assert_match %(target="tva-pieces-onglets"), response.body
    assert_select "[data-testid=tva-grid-87]", text: /100,00/
    assert_select "[data-testid=tva-grid-56]", text: /21,00/

    champ("expense", ex, "billing_zone", "intra_eu")
    champ("expense", ex, "supply_nature", "goods")
    assert_equal %w[intra_eu goods], [ ex.reload.billing_zone, ex.supply_nature ]
    assert_select "[data-testid=tva-grid-86]", text: /100,00/

    be = depense(name: "Imprimerie")
    champ("expense", be, "vat_rate", "6")
    assert_equal 600, be.reload.vat_cents
    champ("expense", be, "expense_type", "merchandise")
    champ("expense", be, "invoice_date", "2026-09-30")
    assert_equal [ "merchandise", Date.new(2026, 9, 30) ], [ be.reload.expense_type, be.invoice_date ]
    assert be.journal_events.any? { |e| e.action == "updated" }
  end

  test "recette : rubrique, taux, pôle, date, statut" do
    rev = recette(vat_rate: "0", legal_rubric: "autres")
    assert_includes VatReturn.new(@hub, VatReturn::Quarter.new(2026, 3), structure: @structure).record_issues(rev).map { _1[:key] }, :zero_rate
    champ("revenue", rev, "legal_rubric", "subsides")
    assert_equal "subsides", rev.reload.legal_rubric
    champ("revenue", rev, "vat_rate", "exempt")
    champ("revenue", rev, "pole_id", @academy.id)
    champ("revenue", rev, "date", "2026-07-01")
    champ("revenue", rev, "status", "confirmed")
    rev.reload
    assert_equal [ "exempt", @academy.id, Date.new(2026, 7, 1), "confirmed" ], [ rev.vat_rate, rev.pole_id, rev.date, rev.status ]
  end

  test "contrepartie : un contact connu se relie, un fournisseur inconnu reste en texte, un client inconnu devient une organisation" do
    google = @hub.contacts.create!(kind: "organisation", organisation_name: "Google Ireland")
    ex = depense
    champ("expense", ex, "contrepartie", "  google ireland ")
    assert_equal [ google, "Google Ireland" ], [ ex.reload.supplier_contact, ex.supplier ]
    champ("expense", ex, "contrepartie", "Boulangerie du coin")
    assert_equal [ nil, "Boulangerie du coin" ], [ ex.reload.supplier_contact, ex.supplier ]

    rev = recette
    assert_difference -> { @hub.contacts.count }, 1 do
      champ("revenue", rev, "contrepartie", "Commune d'Yvoir")
    end
    assert_equal "Commune d'Yvoir", rev.reload.contact.organisation_name
    champ("revenue", rev, "contrepartie", "")
    assert_nil rev.reload.contact
  end

  test "n° TVA : normalisé sur le contact, créé depuis le fournisseur en texte, refusé sans contrepartie ou mal formé" do
    ex = depense(supplier: "Infomaniak", billing_zone: "intra_eu", eu_vat_rate: "21")
    champ("expense", ex, "vat_number", "che-103.167.648")
    assert_response :success
    contact = ex.reload.supplier_contact
    assert_equal [ "Infomaniak", "CHE103167648" ], [ contact.organisation_name, contact.vat_number ]

    champ("expense", ex, "vat_number", "12")
    assert_response :unprocessable_entity
    assert_equal "CHE103167648", contact.reload.vat_number
    assert_select "[data-testid=cellule-erreur]", text: /forme d'un n° TVA/

    rev = recette(vat_rate: "intracom")
    champ("revenue", rev, "vat_number", "FR12345678901")
    assert_response :unprocessable_entity
    assert_select "[data-testid=cellule-erreur]", text: /contrepartie/
  end

  test "un champ hors liste blanche et une pièce d'un autre hub sont refusés" do
    ex = depense
    champ("expense", ex, "amount_excl_vat_cents", "1")
    assert_response :unprocessable_entity
    assert_equal 10_000, ex.reload.amount_excl_vat_cents

    other = hubs(:catalunya).expenses.create!(name: "Ailleurs", amount_excl_vat_euros: "10", vat_rate: "21",
                                              structure: structures(:catalunya_default))
    champ("expense", other, "category", "X")
    assert_response :not_found
  end
end
