require "test_helper"

# 2026-10-29 — le message des factures envoyées par e-mail : celui du pôle de la
# facture, sinon celui de la structure, sinon le texte par défaut.
class InvoiceEmailTemplateTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @structure = structures(:semisto_asbl)
    @structure.update!(name: "Semisto ASBL", iban: "BE68 5390 0754 7034", address: "Rue de la Forêt 1\n5530 Yvoir", next_invoice_number: 39)
    @pole = @hub.poles.create!(label: "Academy")
    @client = @hub.contacts.create!(kind: "person", first_name: "Florence", last_name: "Mertens", email: "florence@example.be",
                                    street: "Rue des Saules 4", postal_code: "4000", city: "Liège", country: "BE")
    @invoice = @hub.sales_invoices.new(structure: @structure, contact: @client, pole: @pole, title: "Formation taille")
    @invoice.lines.build(description: "Journée", quantity: 1, unit_price_euros: "100", vat_rate: "21")
    @invoice.save!
    @invoice.issue!(users(:one), on: Date.new(2026, 10, 29))
  end

  test "sans modèle, le texte par défaut part avec les valeurs de la facture" do
    message = InvoiceEmailTemplate.render(@invoice)
    assert_equal "Facture 39 · Semisto ASBL", message[:subject]
    assert_includes message[:html], "notre facture 39 d'un montant de 121,00 €"
    assert_includes message[:html], "28/11/2026"
    assert_includes message[:html], "+++000/0000/03939+++"
  end

  test "le modèle de la structure s'applique, puis celui du pôle le remplace" do
    @hub.invoice_email_templates.create!(structure: @structure, subject: "Votre {type} {numero}", body: "<p>Bonjour {client}</p>")
    assert_equal "Votre facture 39", InvoiceEmailTemplate.render(@invoice)[:subject]
    assert_includes InvoiceEmailTemplate.render(@invoice)[:html], "Bonjour Florence Mertens"

    @hub.invoice_email_templates.create!(structure: @structure, pole: @pole, subject: "{pole} : {objet}", body: "<p>Merci pour {objet} !</p>")
    message = InvoiceEmailTemplate.render(@invoice)
    assert_equal "Academy : Formation taille", message[:subject]
    assert_includes message[:html], "Merci pour Formation taille!"
  end

  test "une note de crédit n'a pas de phrase de paiement, et pas de paragraphe vide" do
    note = @invoice.build_credit_note(users(:one)).tap(&:save!).issue!(users(:one))
    message = InvoiceEmailTemplate.render(note)
    assert_equal "Note de crédit 40 · Semisto ASBL", message[:subject]
    refute_includes message[:html], "régler"
    refute_match %r{<p>\s*</p>}, message[:html]
  end

  test "les valeurs sont échappées dans le HTML, une variable inconnue reste telle quelle" do
    @client.update!(last_name: "<b>Mertens</b>")
    invoice = @hub.sales_invoices.new(structure: @structure, contact: @client, title: "X")
    invoice.lines.build(description: "Y", quantity: 1, unit_price_euros: "10", vat_rate: "21")
    invoice.save!
    invoice.issue!(users(:one))
    @hub.invoice_email_templates.create!(structure: @structure, subject: "{inconnue}", body: "<p>{client}</p>")
    message = InvoiceEmailTemplate.render(invoice)
    assert_equal "{inconnue}", message[:subject]
    assert_includes message[:html], "&lt;b&gt;Mertens&lt;/b&gt;"
  end

  test "un seul modèle par structure et par pôle" do
    @hub.invoice_email_templates.create!(structure: @structure, subject: "A")
    refute @hub.invoice_email_templates.new(structure: @structure, subject: "B").valid?
    assert @hub.invoice_email_templates.new(structure: @structure, pole: @pole, subject: "C").valid?
  end
end
