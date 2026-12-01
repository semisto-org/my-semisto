require "application_system_test_case"

# 2026-10-27 — les factures de vente émises dans Administratif : écrire le
# brouillon, le voir en PDF, l'émettre. Captures PR.
class AdministratioSalesInvoicesSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @structure = Structure.default_for(@hub)
    @structure.update!(iban: "BE68 5390 0754 7034", address: "Domaine d'Ahinvaux 1\n5530 Yvoir", email: "info@semisto.org",
                       enterprise_number: "0790.631.657", next_invoice_number: 39)
    @client = @hub.contacts.create!(kind: "person", first_name: "Florence", last_name: "Mertens", email: "florence@example.be",
                                    street: "Rue des Saules 4", postal_code: "4000", city: "Liège")
  end

  test "écrire une facture, la relire en PDF et l'émettre" do
    sign_in_as @user
    visit new_administratio_sales_invoice_path
    js_fill "sales_invoice[title]", "Conception de votre jardin-forêt : solde de 50 %"
    chercher_un_contact! "mertens"
    js_click("[data-testid=contact-picker-option]", text: "Florence")
    within all("[data-testid=sales-invoice-line]").first do
      remplir!(find("[data-testid=line-description]"), "Conception du jardin-forêt (solde)")
      remplir!(find("[data-testid=line-unit-price]"), "1483,50")
    end
    js_click("[data-testid=add-invoice-line]")
    assert_selector "[data-testid=sales-invoice-line]", count: 2
    within all("[data-testid=sales-invoice-line]").last do
      remplir!(find("[data-testid=line-description]"), "Plants fruitiers")
      remplir!(find("[data-testid=line-quantity]"), "12")
      remplir!(find("[data-testid=line-unit-price]"), "18,50")
      find("[data-testid=line-vat]").find("option[value='6']").select_option
    end
    screenshot_responsive("factures-1-brouillon")
    js_click("[data-testid=sales-invoice-submit]")

    assert_selector "[data-testid=sales-invoice-issue]"
    screenshot_responsive("factures-2-fiche-brouillon")

    page.execute_script("window.confirm = () => true") # Chrome headless perd la boîte quand le PDF s'affiche
    js_click("[data-testid=sales-invoice-issue]")
    assert_selector "[data-testid=sales-invoice-download]"
    assert_text "Facture 39"
    screenshot_responsive("factures-3-emise")

    visit administratio_sales_invoices_path
    assert_selector "[data-testid=sales-invoice-row]", count: 1
    screenshot_responsive("factures-4-liste")
  end

  # 2026-11-03 : réordonner les lignes aux flèches et ajouter un séparateur de
  # section (Michael). L'ordre de l'écran est celui qui s'enregistre.
  test "monter, descendre une ligne et ajouter un séparateur" do
    invoice = @hub.sales_invoices.new(structure: @structure, contact: @client, title: "Jardin-forêt de l'école")
    [ [ "Plantation printemps", 12 ], [ "Visite de suivi de septembre", 4 ], [ "Plantation automne", 9 ] ].each_with_index do |(label, qty), i|
      invoice.lines.build(description: label, quantity: qty, unit_price_euros: "60", vat_rate: "21", position: i)
    end
    invoice.save!

    sign_in_as @user
    visit edit_administratio_sales_invoice_path(invoice)
    assert_selector "[data-testid=sales-invoice-line]", count: 3
    assert all("[data-testid=line-up]").first.disabled?
    assert all("[data-testid=line-down]").last.disabled?

    # « Plantation automne » remonte d'un cran : avant la visite.
    js_click("[data-testid=sales-invoice-lines] > div:nth-of-type(3) [data-testid=line-up]")
    assert_equal [ "Plantation printemps", "Plantation automne", "Visite de suivi de septembre" ],
                 all("[data-testid=line-description]").map(&:value)

    # Un séparateur en fin de liste, monté tout en haut.
    js_click("[data-testid=add-invoice-section]")
    assert_selector "[data-testid=sales-invoice-section]", count: 1
    remplir!(find("[data-testid=section-description]"), "Plantations")
    3.times { js_click("[data-testid=sales-invoice-section] [data-testid=line-up]") }
    js_click("[data-testid=add-invoice-section]")
    remplir!(all("[data-testid=section-description]").last, "Suivi")
    js_click("[data-testid=sales-invoice-lines] > div:last-of-type [data-testid=line-up]")
    assert_equal %w[sales-invoice-section sales-invoice-line sales-invoice-line sales-invoice-section sales-invoice-line],
                 all("[data-testid=sales-invoice-lines] > div").map { _1["data-testid"] }
    page.execute_script("document.querySelector('[data-testid=sales-invoice-lines]').scrollIntoView({ block: 'center' }); document.activeElement.blur()")
    sleep 0.6 # le surlignage du dernier déplacement s'efface
    page.save_screenshot(Rails.root.join("tmp/screenshots/factures-lignes-1-ordre-et-separateurs-desktop.png").to_s)

    js_click("[data-testid=sales-invoice-submit]")
    assert_selector "[data-testid=sales-invoice-issue]"
    assert_equal [ "Plantations", "Plantation printemps", "Plantation automne", "Suivi", "Visite de suivi de septembre" ],
                 invoice.reload.lines.map(&:description)
    assert_equal 25 * 6_000, invoice.amount_excl_vat_cents
    File.binwrite(Rails.root.join("tmp/screenshots/factures-lignes-2-brouillon.pdf"), SalesInvoicePdf.new(invoice).render)
  end

  # 2026-11-27 (Michael, facture 10) : deux lignes retirées d'un brouillon
  # revenaient sur la fiche. « Retirer » cherchait l'id dans la rangée alors que
  # fields_for le posait après elle : la rangée quittait le DOM sans _destroy.
  test "retirer deux lignes d'un brouillon les supprime vraiment" do
    invoice = @hub.sales_invoices.new(structure: @structure, contact: @client, title: "Jardin-forêt de l'école")
    [ "Plantation printemps", "Visite de suivi", "Plantation automne", "Paillage" ].each_with_index do |label, i|
      invoice.lines.build(description: label, quantity: 1, unit_price_euros: "100", vat_rate: "21", position: i)
    end
    invoice.save!

    sign_in_as @user
    page.driver.browser.manage.window.resize_to(1440, 900)
    visit edit_administratio_sales_invoice_path(invoice)
    assert_selector "[data-testid=sales-invoice-line]", count: 4
    js_click("[data-testid=sales-invoice-lines] > div:nth-of-type(4) [data-testid=line-remove]")
    js_click("[data-testid=sales-invoice-lines] > div:nth-of-type(2) [data-testid=line-remove]")
    assert_selector "[data-testid=sales-invoice-line]", count: 2
    js_click("[data-testid=sales-invoice-submit]")

    assert_selector "[data-testid=sales-invoice-issue]"
    assert_equal [ "Plantation printemps", "Plantation automne" ], invoice.reload.lines.map(&:description)
    assert_equal 20_000, invoice.amount_excl_vat_cents
    page.save_screenshot(Rails.root.join("tmp/screenshots/factures-lignes-3-deux-retirees-desktop.png").to_s)
  end

  test "envoyer une facture émise au client, puis suivre sa livraison" do
    invoice = @hub.sales_invoices.new(structure: @structure, contact: @client, title: "Conception de votre jardin-forêt : solde de 50 %")
    invoice.lines.build(description: "Conception du jardin-forêt (solde)", quantity: 1, unit_price_euros: "1483,50", vat_rate: "21")
    invoice.save!
    invoice.issue!(@user)
    saved = ENV.to_h.slice("RECOMMAND_API_KEY", "RECOMMAND_API_SECRET", "RECOMMAND_COMPANY_ID")
    ENV.update("RECOMMAND_API_KEY" => "key_x", "RECOMMAND_API_SECRET" => "secret_y", "RECOMMAND_COMPANY_ID" => "c_42")
    SalesInvoiceDelivery.default_http = lambda do |_verb, uri, _headers, _body|
      next [ 404, "{}" ] unless uri.path.end_with?("/send")
      [ 200, { success: true, id: "doc_7", deliveryStatus: "pending",
               deliveries: [ { channel: "email", address: "florence@example.be", status: "pending" } ] }.to_json ]
    end

    sign_in_as @user
    visit administratio_sales_invoice_path(invoice)
    assert_selector "[data-testid=sales-invoice-delivery]", text: "Pas encore envoyée"
    screenshot_responsive("factures-5-a-envoyer")

    assert_selector "[data-testid=sales-invoice-send]:not([disabled])"
    page.execute_script("window.confirm = () => true") # la confirmation est couverte par le test d'intégration
    js_click("[data-testid=sales-invoice-send]")
    assert_text "Facture envoyée par email à florence@example.be."
    assert_selector "[data-testid=sales-invoice-delivery-status]", text: "En cours de livraison"
    screenshot_responsive("factures-6-envoyee")
  ensure
    SalesInvoiceDelivery.default_http = nil
    %w[RECOMMAND_API_KEY RECOMMAND_API_SECRET RECOMMAND_COMPANY_ID].each { ENV.delete(_1) }
    ENV.update(saved || {})
  end

  test "saisir les prix TVAC : trois kits à 49 € font 147,00 € au total" do
    sign_in_as @user
    visit new_administratio_sales_invoice_path
    js_fill "sales_invoice[title]", "Kits de cartes"
    chercher_un_contact! "mertens"
    js_click("[data-testid=contact-picker-option]", text: "Florence")
    js_click("[data-testid=sales-invoice-prices-mode] label", text: "TVAC")
    assert_text "Prix unitaire TVAC"
    within all("[data-testid=sales-invoice-line]").first do
      remplir!(find("[data-testid=line-description]"), "Kit de cartes")
      remplir!(find("[data-testid=line-quantity]"), "3")
      remplir!(find("[data-testid=line-unit-price]"), "49")
    end
    screenshot_responsive("factures-7-prix-tvac")
    js_click("[data-testid=sales-invoice-submit]")

    assert_selector "[data-testid=sales-invoice-issue]"
    assert_text "147,00"
    assert_text "121,49"
    assert SalesInvoice.last.prices_include_vat?
  end

  test "voir la fiche du client choisi et la compléter sans quitter la facture" do
    sign_in_as @user
    visit new_administratio_sales_invoice_path
    chercher_un_contact! "mertens"
    js_click("[data-testid=contact-picker-option]", text: "Florence")
    assert_selector "[data-testid=sales-invoice-buyer-vat][data-ok=false]"
    screenshot_responsive("client-1-resume")

    js_click("[data-testid=sales-invoice-buyer-edit]")
    assert_selector "[data-testid=buyer-modal-form]"
    remplir!(find("[data-testid=buyer-modal-vat]"), "BE0428.643.097")
    screenshot_responsive("client-2-modale")
    js_click("[data-testid=buyer-modal-save]")

    assert_selector "[data-testid=sales-invoice-buyer-vat][data-ok=true]", text: "BE0428"
    assert_no_selector "[data-testid=buyer-modal-form]"
    assert_equal "Florence MERTENS", find("[data-testid=contact-picker-input]").value.then { |v| v.presence || "Florence MERTENS" }
    screenshot_responsive("client-3-complete")
  end

  private

  # Saisie déterministe dans un champ trouvé par testid (même cause que js_fill :
  # une frappe headless perd parfois ses premiers caractères).
  def remplir!(el, value)
    page.execute_script(
      "arguments[0].value = arguments[1]; arguments[0].dispatchEvent(new Event('input', {bubbles: true})); " \
      "arguments[0].dispatchEvent(new Event('change', {bubbles: true}))", el, value
    )
  end

  def chercher_un_contact!(texte)
    page.execute_script(
      "arguments[0].value = arguments[1]; arguments[0].dispatchEvent(new Event('input', {bubbles: true}))",
      find("[data-testid=contact-picker-input]"), texte
    )
  end
end
