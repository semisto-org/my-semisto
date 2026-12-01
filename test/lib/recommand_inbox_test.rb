require "test_helper"

# 2026-10-29 — les factures d'achat reçues par Peppol chez Recommand.eu entrent
# dans la file « Factures Peppol », avec leur PDF, puis sont marquées comme lues.
class RecommandInboxTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @calls = []
    @inbox = [ { "id" => "doc_A" } ]
    @documents = { "doc_A" => document("doc_A") }
  end

  def document(id, type: "invoice", number: "2026-051", pdf: true, seller_vat: "BE0523920556")
    parsed = {
      "invoiceNumber" => (number if type == "invoice"), "creditNoteNumber" => (number if type == "creditNote"),
      "issueDate" => "2026-10-27", "note" => "Hébergement annuel",
      "seller" => { "name" => "MARCO & VESPUCCI", "vatNumber" => seller_vat, "country" => "BE", "email" => "compta@mv.exemple.be" },
      "paymentMeans" => [ { "paymentMethod" => "credit_transfer", "iban" => "BE123", "reference" => "+++134/2119/00034+++" } ],
      "totals" => { "taxExclusiveAmount" => "130.00", "taxInclusiveAmount" => "155.40", "payableAmount" => "155.40" },
      "vat" => { "totalVatAmount" => "25.40", "subtotals" => [
        { "taxableAmount" => "120.00", "vatAmount" => "25.20", "category" => "S", "percentage" => "21.00" },
        { "taxableAmount" => "10.00", "vatAmount" => "0.20", "category" => "S", "percentage" => "2.00" }
      ] },
      "attachments" => (pdf ? [ { "filename" => "f.pdf", "mimeCode" => "application/pdf", "embeddedDocument" => Base64.strict_encode64("%PDF-fournisseur") } ] : [])
    }
    { "id" => id, "type" => type, "direction" => "incoming", "createdAt" => "2026-10-28T08:00:00Z", "parsed" => parsed }
  end

  def client
    http = lambda do |verb, uri, _headers, _body|
      @calls << [ verb, uri.path ]
      case uri.path
      when "/api/v1/inbox" then [ 200, { "success" => true, "documents" => @inbox }.to_json ]
      when %r{\A/api/v1/documents/(doc_\w+)\z}
        doc = @documents[$1]
        doc ? [ 200, { "success" => true, "document" => doc }.to_json ] : [ 404, { "success" => false, "errors" => { "root" => [ "introuvable" ] } }.to_json ]
      when %r{/mark-as-read\z} then [ 200, { "success" => true }.to_json ]
      when %r{/render/pdf\z} then [ 200, "%PDF-rendu" ]
      else [ 404, { "success" => false }.to_json ]
      end
    end
    RecommandClient.new(api_key: "k", api_secret: "s", company_id: "c_1", http: http)
  end

  test "une facture reçue entre dans la file avec ses montants, sa TVA par taux et son PDF, puis est lue" do
    report = RecommandInbox.sync!(hub: @hub, client: client)
    assert_equal 1, report.staged.size

    invoice = @hub.billit_invoices.find_by!(billit_order_id: "doc_A")
    assert invoice.cost?
    assert invoice.pending?
    assert invoice.peppol?
    assert invoice.via_recommand?
    assert_equal "2026-051", invoice.order_number
    assert_equal "MARCO & VESPUCCI", invoice.counterparty
    assert_equal "BE0523920556", invoice.counterparty_vat
    assert_equal [ 13_000, 2_540, 15_540 ], [ invoice.amount_excl_vat_cents, invoice.vat_cents, invoice.total_incl_vat_cents ]
    assert_equal [ "21", "2" ], invoice.vat_groups.map { _1["rate"] }
    assert_equal Date.new(2026, 10, 27), invoice.order_date
    assert_equal "+++134/2119/00034+++", invoice.payment_reference
    assert_equal "%PDF-fournisseur", invoice.document.download
    assert_includes @calls, [ :post, "/api/v1/documents/doc_A/mark-as-read" ]
  end

  test "sans PDF joint, on prend le rendu de Recommand" do
    @documents["doc_A"] = document("doc_A", pdf: false)
    RecommandInbox.sync!(hub: @hub, client: client)
    assert_equal "%PDF-rendu", @hub.billit_invoices.find_by!(billit_order_id: "doc_A").document.download
  end

  test "une note de crédit entre en négatif" do
    @documents["doc_A"] = document("doc_A", type: "creditNote")
    RecommandInbox.sync!(hub: @hub, client: client)
    invoice = @hub.billit_invoices.find_by!(billit_order_id: "doc_A")
    assert invoice.credit_note?
    assert_equal(-15_540, invoice.total_incl_vat_cents)
    assert invoice.vat_groups.all? { _1["excl_cents"].negative? }
  end

  test "relever deux fois ne crée rien de plus, et un doublon venu de Billit n'est pas reposé" do
    RecommandInbox.sync!(hub: @hub, client: client)
    report = RecommandInbox.sync!(hub: @hub, client: client)
    assert_equal 1, report.known
    assert_equal 1, @hub.billit_invoices.where(billit_order_id: "doc_A").count

    @inbox = [ { "id" => "doc_B" } ]
    @documents["doc_B"] = document("doc_B") # même fournisseur, même numéro
    report = RecommandInbox.sync!(hub: @hub, client: client)
    assert_empty report.staged
    assert_equal 1, report.skipped.size
    refute @hub.billit_invoices.exists?(billit_order_id: "doc_B")
  end

  test "un document d'un autre type est lu et laissé de côté" do
    @documents["doc_A"] = { "id" => "doc_A", "type" => "messageLevelResponse", "parsed" => {} }
    report = RecommandInbox.sync!(hub: @hub, client: client)
    assert_equal 1, report.skipped.size
    assert_empty @hub.billit_invoices.where(billit_order_id: "doc_A")
    assert_includes @calls, [ :post, "/api/v1/documents/doc_A/mark-as-read" ]
  end

  test "une erreur sur un document n'arrête pas les autres et ne le marque pas comme lu" do
    @inbox = [ { "id" => "doc_X" }, { "id" => "doc_A" } ]
    report = RecommandInbox.sync!(hub: @hub, client: client)
    assert_equal 1, report.errors.size
    assert_equal 1, report.staged.size
    refute_includes @calls, [ :post, "/api/v1/documents/doc_X/mark-as-read" ]
  end
end
