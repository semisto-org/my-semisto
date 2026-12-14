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

  test "une adresse déjà saisie n'est pas écrasée, mais le registre se reprend d'un clic" do
    contact = @hub.contacts.create!(kind: "organisation", organisation_name: "Commune de Gesves", street: "Ancienne adresse 1",
                                    postal_code: "5340", city: "Gesves", country: "BE")
    # La modale « client de la facture » de la v1 (`administratio/invoice_buyers/edit`) porte le même contrôleur
    # Stimulus `vat-lookup` que la fiche contact : le banc l'éprouve ici, avec les mêmes champs (`#contact_street`)
    # et les mêmes transports posés. L'écran React de la facture (`EditionClient`) a son propre geste, éprouvé en
    # vitest (`Factures.test.tsx`) et côté API (`api_my_administratif_registre_tva_test.rb`), pas par ce banc.
    InterfaceGrant.create!(user: @user, interface: "contacto", hub: @hub)

    sign_in_as @user
    visit edit_contacto_contact_path(contact, ancienne: 1)
    remplir!(find("[data-testid=contact-vat-number] input"), "BE0428643097")

    assert_selector "[data-testid=vat-lookup-peppol-yes]"
    assert_equal "Ancienne adresse 1", find("#contact_street").value
    screenshot_responsive("tva-2-fiche-contact")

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
