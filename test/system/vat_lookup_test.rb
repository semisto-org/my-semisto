require "application_system_test_case"

# 2026-10-28 — le n° de TVA remplit la fiche contact (VIES) et dit si
# l'entreprise est sur Peppol (Recommand) : dans Contacts et dans la modale du
# client d'une facture. Sans réseau : les deux transports sont posés ici.
class VatLookupSystemTest < ApplicationSystemTestCase
  GESVES = { isValid: true, userError: "VALID", name: "Commune de Gesves",
             address: "Chaussée de Gramptinne 112\n5340 Gesves" }.to_json

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @saved_env = ENV.to_h.slice("RECOMMAND_API_KEY", "RECOMMAND_API_SECRET", "RECOMMAND_COMPANY_ID")
    ENV.update("RECOMMAND_API_KEY" => "key_x", "RECOMMAND_API_SECRET" => "secret_y", "RECOMMAND_COMPANY_ID" => "c_42")
    ViesClient.default_http = ->(_uri) { [ 200, GESVES ] }
    SalesInvoiceDelivery.default_http = lambda do |_verb, uri, _headers, body|
      next [ 404, "{}" ] unless uri.path == "/api/v1/verify"
      [ 200, { success: true, isValid: JSON.parse(body)["peppolAddress"].start_with?("0208:") }.to_json ]
    end
  end

  teardown do
    ViesClient.default_http = VIES_SILENT
    SalesInvoiceDelivery.default_http = nil
    %w[RECOMMAND_API_KEY RECOMMAND_API_SECRET RECOMMAND_COMPANY_ID].each { ENV.delete(_1) }
    ENV.update(@saved_env)
  end

  test "un nouveau contact : le n° de TVA remplit nom et adresse, et dit « Sur Peppol »" do
    InterfaceGrant.create!(user: @user, interface: "contacto", hub: @hub)
    sign_in_as @user
    visit new_contacto_contact_path
    find("#contact_kind option[value=organisation]").select_option
    remplir!(find("#contact_vat_number"), "BE0428.643.097")

    assert_selector "[data-testid=vat-lookup-peppol-yes]", text: "Sur Peppol"
    assert_selector "[data-testid=vat-lookup-status]", text: "Registre TVA : Commune de Gesves"
    assert_equal "Commune de Gesves", find("#contact_organisation_name").value
    assert_equal "Chaussée de Gramptinne 112", find("#contact_street").value
    assert_equal "5340", find("#contact_postal_code").value
    assert_equal "Gesves", find("#contact_city").value
    assert_equal "BE", find("#contact_country").value
    screenshot_responsive("tva-1-nouveau-contact")
  end

  test "une adresse déjà saisie n'est pas écrasée, mais le registre se reprend d'un clic" do
    contact = @hub.contacts.create!(kind: "organisation", organisation_name: "Commune de Gesves", street: "Ancienne adresse 1",
                                    postal_code: "5340", city: "Gesves", country: "BE")
    @hub.sales_invoices.create!(structure: Structure.default_for(@hub), contact: contact, title: "Plantation")
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)

    sign_in_as @user
    visit edit_administratio_sales_invoice_path(@hub.sales_invoices.last)
    js_click("[data-testid=sales-invoice-buyer-edit]")
    assert_selector "[data-testid=buyer-modal-form]"
    remplir!(find("[data-testid=buyer-modal-vat]"), "BE0428643097")

    assert_selector "[data-testid=vat-lookup-peppol-yes]"
    assert_equal "Ancienne adresse 1", find("#contact_street").value
    screenshot_responsive("tva-2-modale-facture")

    js_click("[data-testid=vat-lookup-apply]")
    assert_equal "Chaussée de Gramptinne 112", find("#contact_street").value
    assert_no_selector "[data-testid=vat-lookup-apply]"
  end

  private

  def remplir!(el, value)
    page.execute_script(
      "arguments[0].value = arguments[1]; arguments[0].dispatchEvent(new Event('input', {bubbles: true})); " \
      "arguments[0].dispatchEvent(new Event('change', {bubbles: true}))", el, value
    )
  end
end
