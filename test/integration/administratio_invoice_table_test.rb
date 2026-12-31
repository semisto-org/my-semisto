require "test_helper"

# 2026-11-01 (Michael) — les factures de vente « façon Airtable » : colonnes
# retenues par personne, sans pagination, totaux signés en pied ; un brouillon
# s'édite en ligne et dans le panneau, une facture émise reste figée.
class AdministratioInvoiceTableTest < ActionDispatch::IntegrationTest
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

  def draft_invoice(title = "Formation taille", price = "100,00")
    @hub.sales_invoices.create!(title: title, structure: @structure, contact: @client,
                                lines_attributes: [ { description: "Journée", quantity: 1, unit_price_euros: price, vat_rate: "21" } ])
  end

  # Les 55 factures sans pagination, le total en pied et l'ordre des colonnes sont prouvés par
  # `api_my_administration_invoices_test.rb` (« 55 factures sans pagination »). La liste v1 mène à l'écran React.
  test "la liste v1 mène à l'écran React, onglet et recherche emportés" do
    get administratio_sales_invoices_path(status: "draft", q: "taille")
    assert_redirected_to "/app/administration/invoices?q=taille&status=draft"
  end

  test "un brouillon s'édite en ligne ; une facture émise est figée" do
    draft = draft_invoice
    patch champ_administratio_sales_invoice_path(draft), params: { field: "title", value: "Taille d'hiver" }, headers: STREAM
    assert_response :success
    assert_equal "Taille d'hiver", draft.reload.title
    patch champ_administratio_sales_invoice_path(draft), params: { field: "due_date", value: "2026-12-15" }, headers: STREAM
    assert_equal Date.new(2026, 12, 15), draft.reload.due_date

    draft.issue!(@user)
    patch champ_administratio_sales_invoice_path(draft), params: { field: "title", value: "Autre" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_equal "Taille d'hiver", draft.reload.title
    # (La cellule de l'objet porte son `title` dans l'écran React : `Factures.test.tsx`.)
  end

  test "la facture s'ouvre dans le panneau ; un brouillon s'y modifie et la ligne suit" do
    draft = draft_invoice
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

    # Sans le cadre : la page complète est celle de l'écran React (tiroir `?piece=`) ; le PDF reste un lien v1.
    get administratio_sales_invoice_path(draft)
    assert_redirected_to "/app/administration/invoices?record=#{draft.id}"
  end
end
