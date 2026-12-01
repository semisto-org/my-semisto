require "test_helper"

# 2026-11-01 (Michael) — les factures de vente « façon Airtable » : colonnes
# retenues par personne, sans pagination, totaux signés en pied ; un brouillon
# s'édite en ligne et dans le panneau, une facture émise reste figée.
class AdministratioTableauFacturesTest < ActionDispatch::IntegrationTest
  STREAM = { "Accept" => "text/vnd.turbo-stream.html, text/html" }.freeze
  FRAME = { "Turbo-Frame" => "document_modal" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @structure = structures(:semisto_asbl)
    @structure.update!(iban: "BE68 5390 0754 7034", address: "Rue de la Forêt 1\n5530 Yvoir", next_invoice_number: 39)
    @client = @hub.contacts.create!(kind: "organisation", organisation_name: "Atelier Vert SRL", email: "compta@ateliervert.exemple.be",
                                    street: "Rue des Saules 4", postal_code: "4000", city: "Liège")
  end

  def brouillon(titre = "Formation taille", prix = "100,00")
    @hub.sales_invoices.create!(title: titre, structure: @structure, contact: @client,
                                lines_attributes: [ { description: "Journée", quantity: 1, unit_price_euros: prix, vat_rate: "21" } ])
  end

  test "tableau : colonnes, toutes les factures, totaux en pied" do
    55.times { |i| brouillon("Facture #{i}", "10,00") }
    get administratio_sales_invoices_path
    assert_select "[data-testid=sales-invoice-row]", 55
    assert_select "[data-testid=sales_invoices-footer-total]", text: /665,50/
    assert_select "[data-testid=sales_invoices-footer-label]", text: /55 factures/
    assert_select "style[data-table-columns-target=style]", text: /\[data-col="structure"\]/
    assert_equal Administratio::TableColumns::TABLES["sales_invoices"][:columns],
                 css_select("[data-testid=sales-invoices-table] thead th[data-col]").map { _1["data-col"] }
  end

  test "un brouillon s'édite en ligne ; une facture émise est figée" do
    draft = brouillon
    patch champ_administratio_sales_invoice_path(draft), params: { field: "title", value: "Taille d'hiver" }, headers: STREAM
    assert_response :success
    assert_equal "Taille d'hiver", draft.reload.title
    patch champ_administratio_sales_invoice_path(draft), params: { field: "due_date", value: "2026-12-15" }, headers: STREAM
    assert_equal Date.new(2026, 12, 15), draft.reload.due_date

    draft.issue!(@user)
    patch champ_administratio_sales_invoice_path(draft), params: { field: "title", value: "Autre" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_equal "Taille d'hiver", draft.reload.title
    get administratio_sales_invoices_path
    assert_select "[data-testid=sales-invoice-cell-title][title]"
  end

  test "la facture s'ouvre dans le panneau ; un brouillon s'y modifie et la ligne suit" do
    draft = brouillon
    get administratio_sales_invoice_path(draft), headers: FRAME
    assert_select "turbo-frame#document_modal [data-testid=sales-invoice-drawer]"
    assert_select "[data-testid=sales-invoice-drawer-edit]"
    assert_select "[data-testid=sales-invoice-pdf]", 0

    get edit_administratio_sales_invoice_path(draft), headers: FRAME
    assert_select "[data-testid=sales-invoice-edit-drawer] [data-testid=sales-invoice-form]"

    patch administratio_sales_invoice_path(draft), params: { sales_invoice: { title: "Taille de printemps" } }, headers: STREAM.merge(FRAME)
    assert_response :success
    assert_equal "Taille de printemps", draft.reload.title
    assert_match "sales-invoice-drawer-saved", response.body
    assert_match %(target="#{ActionView::RecordIdentifier.dom_id(draft, :rangee)}"), response.body

    # Sans le cadre : la page complète, PDF compris.
    get administratio_sales_invoice_path(draft)
    assert_select "[data-testid=sales-invoice-pdf] iframe"
  end
end
