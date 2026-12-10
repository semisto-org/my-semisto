require "test_helper"

# 2026-11-01 (Michael) — le répertoire des fournisseurs « façon Airtable » :
# colonnes retenues par personne, sans pagination, totaux en pied ; la ligne
# s'ouvre dans le panneau latéral, la fiche de facturation s'y modifie ou
# depuis sa cellule.
class AdministratioTableauFournisseursTest < ActionDispatch::IntegrationTest
  STREAM = { "Accept" => "text/vnd.turbo-stream.html, text/html" }.freeze
  FRAME = { "Turbo-Frame" => "document_modal" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @brico = @hub.contacts.create!(kind: "organisation", organisation_name: "Brico Namur")
  end

  def depense(supplier: "", contact: nil, euros: 100, status: "paid")
    @hub.expenses.create!(name: "Achat", supplier: supplier, supplier_contact: contact, amount_excl_vat_euros: euros.to_s,
                          vat_rate: "21", status: status, payment_type: "bank_transfer", invoice_date: Date.new(2026, 3, 10))
  end

  test "colonnes retenues, pas de pagination, totaux en pied" do
    depense(contact: @brico, euros: 100, status: "ready_for_payment")
    105.times { |i| depense(supplier: "Fournisseur #{i}", euros: 1) }
    get administratio_fournisseurs_path(annee: "")
    assert_select "[data-testid=fournisseur-row]", 106
    assert_select "[data-testid=suppliers-footer-depenses]", text: /205,00/
    assert_select "[data-testid=suppliers-footer-a_payer]", text: /121,00/
    assert_select "[data-testid=suppliers-footer-label]", text: /106 fournisseurs/
    assert_select "style[data-table-columns-target=style]", text: /\[data-col="email"\]/

    ordre = %w[vat_number name] + (Administratio::TableColumns::TABLES["suppliers"][:columns] - %w[vat_number name])
    patch administratio_table_columns_path("suppliers"), params: { order: ordre, hidden: %w[name semos] }, as: :json
    get administratio_fournisseurs_path(annee: "")
    assert_equal ordre, css_select("[data-testid=fournisseurs-table] thead th[data-col]").map { _1["data-col"] }
    assert_select "style[data-table-columns-target=style]", text: /\[data-col="semos"\]/
    assert_select "style[data-table-columns-target=style]", text: /\[data-col="name"\]/, count: 0
  end

  test "la ligne s'ouvre dans le panneau ; sans le cadre, le tiroir de l'écran React" do
    depense(contact: @brico)
    depense(supplier: "Proxy Delhaize")
    get administratio_fournisseur_path(@brico, annee: ""), headers: FRAME
    assert_select "turbo-frame#document_modal [data-testid=fournisseur-tiroir]"
    assert_select "[data-testid=fournisseur-tiroir-modifier]"
    assert_select "[data-testid=fournisseur-tiroir-pieces] li", 1

    get par_nom_administratio_fournisseurs_path(nom: "Proxy Delhaize", annee: ""), headers: FRAME
    assert_select "[data-testid=fournisseur-tiroir]"
    assert_select "[data-testid=fournisseur-tiroir-modifier]", 0

    get administratio_fournisseur_path(@brico, annee: "")
    assert_redirected_to "/app/administratif/fournisseurs?contact=#{@brico.id}&exercice=tous"
  end

  test "la fiche de facturation se modifie dans le panneau, la ligne suit" do
    depense(contact: @brico)
    get edit_administratio_fournisseur_path(@brico, annee: ""), headers: FRAME
    assert_select "[data-testid=fournisseur-edit-form]"

    patch administratio_fournisseur_path(@brico, annee: ""), params: { contact: { city: "Namur", email: "compta@brico.exemple.be" } }, headers: STREAM.merge(FRAME)
    assert_response :success
    assert_equal [ "Namur", "compta@brico.exemple.be" ], @brico.reload.values_at(:city, :email)
    assert_match "fournisseur-tiroir-saved", response.body
    assert_match %(target="#{ActionView::RecordIdentifier.dom_id(@brico, :rangee)}"), response.body

    patch administratio_fournisseur_path(@brico, annee: ""), params: { contact: { vat_number: "BE0000000000" } }, headers: FRAME
    assert_response :unprocessable_content
    assert_select "[data-testid=fournisseur-edit-errors]"
  end

  test "n° de TVA et e-mail s'éditent en ligne ; un numéro invalide est refusé à sa place" do
    depense(contact: @brico)
    patch champ_administratio_fournisseur_path(@brico, annee: ""), params: { field: "email", value: " compta@brico.exemple.be " }, headers: STREAM
    assert_response :success
    assert_equal "compta@brico.exemple.be", @brico.reload.email
    assert_match "compta@brico.exemple.be", response.body

    patch champ_administratio_fournisseur_path(@brico, annee: ""), params: { field: "vat_number", value: "BE123" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_match "cellule-erreur", response.body
    assert_nil @brico.reload.vat_number

    patch champ_administratio_fournisseur_path(@brico, annee: ""), params: { field: "organisation_name", value: "X" }, headers: STREAM
    assert_response :unprocessable_entity
  end

  test "isolation hub : le contact d'un autre hub ne s'ouvre ni ne se modifie" do
    autre = hubs(:catalunya).contacts.create!(kind: "organisation", organisation_name: "Ailleurs")
    get edit_administratio_fournisseur_path(autre), headers: FRAME
    assert_response :not_found
    patch champ_administratio_fournisseur_path(autre), params: { field: "email", value: "x@y.be" }, headers: STREAM
    assert_response :not_found
  end
end
