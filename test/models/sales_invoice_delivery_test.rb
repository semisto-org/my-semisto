require "test_helper"

# 2026-10-27 — phase 2 Billit → Recommand.eu : l'envoi d'une facture émise.
# Peppol quand le client y est inscrit (email de secours), email sinon ; le
# document traduit pour Recommand porte nos montants et notre PDF. Sans réseau :
# le transport rend ce que l'API rendrait.
class SalesInvoiceDeliveryTest < ActiveSupport::TestCase
  class HttpStub
    attr_reader :calls

    def initialize(responses = {})
      @responses = responses # "VERB /chemin" → [code, Hash]
      @calls = []
    end

    def call(verb, uri, headers, body)
      @calls << { verb: verb, path: uri.path, body: body && JSON.parse(body) }
      code, payload = @responses.fetch("#{verb.to_s.upcase} #{uri.path}") { [ 404, { "success" => false } ] }
      [ code, JSON.generate(payload) ]
    end

    def sent = calls.find { _1[:path].end_with?("/send") }&.dig(:body)
  end

  SENT = { "success" => true, "id" => "doc_7", "deliveryStatus" => "pending",
           "deliveries" => [ { "channel" => "peppol", "address" => "0208:0428643097", "status" => "pending" } ] }.freeze

  setup do
    @saved_env = ENV.to_h.slice("RECOMMAND_API_KEY", "RECOMMAND_API_SECRET", "RECOMMAND_COMPANY_ID")
    ENV["RECOMMAND_API_KEY"] = "key_x"
    ENV["RECOMMAND_API_SECRET"] = "secret_y"
    ENV["RECOMMAND_COMPANY_ID"] = "c_42"
    @hub = hubs(:wallonie)
    @structure = structures(:semisto_asbl)
    @structure.update!(iban: "BE68 5390 0754 7034", address: "Rue de la Forêt 1\n5530 Yvoir", next_invoice_number: 39)
    @user = users(:one)
  end

  teardown do
    %w[RECOMMAND_API_KEY RECOMMAND_API_SECRET RECOMMAND_COMPANY_ID].each { ENV.delete(_1) }
    @saved_env.each { |k, v| ENV[k] = v }
  end

  def issued(contact_attrs = {}, rate: "21")
    contact = @hub.contacts.create!({ kind: "organisation", organisation_name: "Commune de Gesves", email: "compta@commune.exemple.be",
                                      vat_number: "BE 0428.643.097", street: "Chaussée de Gramptinne 112", postal_code: "5340",
                                      city: "Gesves", country: "BE" }.merge(contact_attrs))
    invoice = @hub.sales_invoices.new(structure: @structure, contact: contact, title: "Plantation du verger communal")
    invoice.lines.build(description: "Plantation", quantity: "2,5", unit_price_euros: "100", vat_rate: rate)
    invoice.save!
    invoice.issue!(@user, on: Date.new(2026, 10, 28))
  end

  test "l'adresse Peppol se forme depuis le numéro d'entreprise ou de TVA" do
    assert_equal "0208:0428643097", SalesInvoicePeppol.address_for("BE 0428.643.097")
    assert_equal "0208:0428643097", SalesInvoicePeppol.address_for("428643097", "BE")
    assert_equal "9957:FR12345678901", SalesInvoicePeppol.address_for("FR12345678901")
    assert_nil SalesInvoicePeppol.address_for("")
    assert_nil SalesInvoicePeppol.address_for("IT123", "IT")
  end

  test "le document Recommand porte le numéro, nos totaux, la ventilation TVA et notre PDF" do
    doc = SalesInvoicePeppol.new(issued).document

    assert_equal "39", doc[:invoiceNumber]
    assert_equal "2026-10-28", doc[:issueDate]
    assert_equal "2026-11-27", doc[:dueDate]
    assert_equal "BE0428643097", doc[:buyer][:vatNumber]
    assert_equal "5340", doc[:buyer][:postalZone]
    assert_equal({ category: "S", percentage: "21.00" }, doc[:lines].first[:vat])
    assert_equal "250.00", doc[:lines].first[:netAmount]
    assert_equal "2.500", doc[:lines].first[:quantity]
    assert_equal({ taxExclusiveAmount: "250.00", taxInclusiveAmount: "302.50", payableAmount: "302.50" }, doc[:totals])
    assert_equal "52.50", doc[:vat][:totalVatAmount]
    assert_equal "BE68539007547034", doc[:paymentMeans].first[:iban]
    assert_match(/\A\+\+\+\d{3}\/\d{4}\/\d{5}\+\+\+\z/, doc[:paymentMeans].first[:reference])
    attachment = doc[:attachments].first
    assert_equal "application/pdf", attachment[:mimeCode]
    assert Base64.strict_decode64(attachment[:embeddedDocument]).start_with?("%PDF")
  end

  test "un taux exonéré ou en autoliquidation porte son motif, comme Peppol l'exige" do
    exempt = SalesInvoicePeppol.new(issued(rate: "exempt")).document[:vat][:subtotals].first
    assert_equal "E", exempt[:category]
    assert exempt[:exemptionReason].present?

    intracom = SalesInvoicePeppol.new(issued({ vat_number: "FR12345678901", country: "FR", email: "compta@exemple.fr" }, rate: "intracom")).document[:vat][:subtotals].first
    assert_equal "AE", intracom[:category]
    assert_equal "VATEX-EU-AE", intracom[:exemptionReasonCode]
  end

  test "client inscrit sur Peppol : envoi par Peppol, email de secours, suivi enregistré" do
    invoice = issued
    stub = HttpStub.new("POST /api/v1/verify" => [ 200, { "success" => true, "isValid" => true } ],
                        "POST /api/v1/c_42/send" => [ 200, SENT ])

    SalesInvoiceDelivery.new(invoice, http: stub).deliver!(@user)

    body = stub.sent
    assert_equal "0208:0428643097", body["recipient"]
    assert_equal "invoice", body["documentType"]
    assert_equal({ "when" => "on_peppol_failure", "to" => [ "compta@commune.exemple.be" ] }, body["email"].slice("when", "to"))
    invoice.reload
    assert_equal "peppol", invoice.delivery_channel
    assert_equal "0208:0428643097", invoice.delivery_address
    assert_equal "doc_7", invoice.recommand_document_id
    assert_equal "pending", invoice.delivery_status
    assert_equal @user, invoice.sent_by
    assert invoice.sent?
  end

  test "particulier sans numéro d'entreprise : email envoyé par My Semisto, sans Recommand, avec notre PDF" do
    invoice = issued({ kind: "person", organisation_name: "", first_name: "Florence", last_name: "Mertens",
                       vat_number: "", email: "florence@example.be" })
    stub = HttpStub.new
    ActionMailer::Base.deliveries.clear

    SalesInvoiceDelivery.new(invoice, http: stub).deliver!(@user)

    assert_empty stub.calls
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ "florence@example.be" ], mail.to
    assert_includes mail.subject, "39"
    assert_includes mail.html_part ? mail.html_part.body.to_s : mail.body.to_s, "302,50"
    pdf = mail.attachments.first
    assert_equal invoice.pdf_filename, pdf.filename
    assert pdf.body.decoded.start_with?("%PDF")
    invoice.reload
    assert_equal "email", invoice.delivery_channel
    assert_equal "florence@example.be", invoice.delivery_address
    assert_equal "delivered", invoice.delivery_status
    assert_nil invoice.recommand_document_id
    assert_not_includes SalesInvoiceDelivery.refreshable, invoice
  end

  test "particulier sans adresse postale : la facture s'émet et part par email, même sans clés Recommand" do
    ENV.delete("RECOMMAND_API_KEY")
    invoice = issued({ kind: "person", organisation_name: "", first_name: "Florence", last_name: "Mertens",
                       vat_number: "", email: "florence@example.be", street: "", postal_code: "", city: "" })
    assert invoice.issued?
    assert_empty SalesInvoiceDelivery.new(invoice).blockers

    SalesInvoiceDelivery.new(invoice).deliver!(@user)
    assert_equal "email", invoice.reload.delivery_channel
  end

  test "un particulier sans email ne peut pas être servi, la raison est dite" do
    invoice = issued({ kind: "person", organisation_name: "", first_name: "Florence", last_name: "Mertens",
                       vat_number: "", email: "" })
    assert_equal [ I18n.t("administratio.sales_invoices.delivery.blockers.no_email") ], SalesInvoiceDelivery.new(invoice).blockers
  end

  test "entreprise absente de Peppol : bascule sur l'email" do
    invoice = issued
    stub = HttpStub.new("POST /api/v1/verify" => [ 200, { "success" => true, "isValid" => false } ],
                        "POST /api/v1/c_42/send" => [ 200, SENT ])
    SalesInvoiceDelivery.new(invoice, http: stub).deliver!(@user)
    assert_nil stub.sent["recipient"]
    assert_equal "email", invoice.reload.delivery_channel
  end

  test "ni Peppol ni email : rien ne part, la raison est dite" do
    invoice = issued({ email: "", organisation_name: "Commune d’Assesse", vat_number: "BE 0790.631.657" })
    stub = HttpStub.new("POST /api/v1/verify" => [ 200, { "success" => true, "isValid" => false } ])
    assert_raises(SalesInvoiceDelivery::NotSendable) { SalesInvoiceDelivery.new(invoice, http: stub).deliver!(@user) }
    assert stub.calls.none? { _1[:path].end_with?("/send") }
  end

  test "un brouillon, une structure sans entreprise Recommand ou des clés absentes bloquent l'envoi" do
    draft = @hub.sales_invoices.create!(structure: @structure, title: "Brouillon")
    assert_includes SalesInvoiceDelivery.new(draft).blockers, I18n.t("administratio.sales_invoices.delivery.blockers.not_issued")

    other = structures(:yggdrasil)
    assert_nil SalesInvoiceDelivery.company_id_for(other)
    other.update!(recommand_company_id: "c_99")
    assert_equal "c_99", SalesInvoiceDelivery.company_id_for(other)

    ENV.delete("RECOMMAND_API_KEY")
    assert_includes SalesInvoiceDelivery.new(issued).blockers, I18n.t("administratio.sales_invoices.delivery.blockers.not_configured")
  end

  test "un refus de Recommand garde ses messages sur la facture, qui reste non envoyée" do
    invoice = issued
    stub = HttpStub.new("POST /api/v1/verify" => [ 200, { "success" => true, "isValid" => true } ],
                        "POST /api/v1/c_42/send" => [ 400, { "success" => false, "errors" => { "document.buyer.vatNumber" => [ "invalide" ] } } ])

    assert_raises(RecommandClient::Error) { SalesInvoiceDelivery.new(invoice, http: stub).deliver!(@user) }
    invoice.reload
    assert_not invoice.sent?
    assert_includes invoice.delivery_error, "document.buyer.vatNumber : invalide"
  end

  test "le suivi se relit chez Recommand, et la passe horaire ne vise que les envois en cours" do
    invoice = issued
    invoice.update!(sent_at: 1.hour.ago, delivery_status: "pending", recommand_document_id: "doc_7", delivery_channel: "peppol")
    stub = HttpStub.new("GET /api/v1/documents/doc_7" => [ 200, { "success" => true, "document" => {
      "id" => "doc_7", "deliveryStatus" => "delivered", "deliveries" => [ { "channel" => "peppol", "status" => "delivered" } ] } } ])

    assert_includes SalesInvoiceDelivery.refreshable, invoice
    SalesInvoiceDelivery.new(invoice, http: stub).refresh!
    assert_equal "delivered", invoice.reload.delivery_status
    assert_not_includes SalesInvoiceDelivery.refreshable, invoice
  end

  test "une facture émise et envoyée reste figée sur tout le reste" do
    invoice = issued
    invoice.update!(sent_at: Time.current, delivery_status: "pending")
    assert_not invoice.update(title: "Autre chose")
  end

  test "en Belgique, une entreprise inscrite seulement sous son n° de TVA (9925) reçoit quand même par Peppol" do
    invoice = issued
    verified = []
    stub = lambda do |_verb, uri, _headers, body|
      payload = body && JSON.parse(body)
      if uri.path == "/api/v1/verify"
        verified << payload["peppolAddress"]
        [ 200, { success: true, isValid: payload["peppolAddress"].start_with?("9925:") }.to_json ]
      else
        [ 200, SENT.to_json ]
      end
    end

    SalesInvoiceDelivery.new(invoice, http: stub).deliver!(@user)
    assert_equal [ "0208:0428643097", "9925:BE0428643097" ], verified
    assert_equal "9925:BE0428643097", invoice.reload.delivery_address
    assert_equal "peppol", invoice.delivery_channel
  end
end
