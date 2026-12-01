require "test_helper"

# Factures d'ACHAT reçues par Peppol, à traiter (2026-10-21). Michael : « soit les
# transformer en dépenses, soit assigner une facture à une dépense existante pour
# qu'on ait le justificatif », puis « les infos [de la facture] permettent de
# définir les taux de TVA et le fournisseur. Si le fournisseur n'existe pas, on
# le crée en tant qu'organisation ».
#
# 2026-10-29 — Billit retiré : les factures entrent par la boîte Recommand.eu
# (`RecommandInbox`), la file et ses gestes n'ont pas changé.
class BillitInvoicePeppolTest < ActiveSupport::TestCase
  # Boîte Recommand factice : les documents servis, déjà décodés (`parsed`).
  class Client
    def initialize(documents) = @documents = documents
    def inbox = @documents.map { { "id" => _1["id"] } }
    def document(id) = @documents.find { _1["id"] == id }
    def mark_as_read(_id) = true
    def render_pdf(_id) = "%PDF-1.4 #{_id}"
  end

  # Un document reçu par Peppol, tel que `GET /documents/{id}` le rend.
  def order(id:, number:, supplier:, date:, excl:, vat:, incl:, paid: true, vat_number: "BE 0654.820.472",
            country: "BE", groups: [])
    { "id" => id.to_s, "type" => "invoice", "direction" => "incoming", "createdAt" => "#{date}T08:00:00Z",
      "parsed" => {
        "invoiceNumber" => number, "issueDate" => date,
        "seller" => { "name" => supplier, "vatNumber" => vat_number, "country" => country, "email" => "factures@example.be" },
        "paymentMeans" => [ { "paymentMethod" => "credit_transfer", "reference" => "+++012/3623/61525+++" } ],
        "totals" => { "taxExclusiveAmount" => excl.to_s, "taxInclusiveAmount" => incl.to_s,
                      "payableAmount" => (paid ? "0.00" : incl.to_s) },
        "vat" => { "totalVatAmount" => vat.to_s, "subtotals" => groups }
      } }
  end

  def group(rate, excl, vat) = { "percentage" => rate.to_s, "taxableAmount" => excl.to_s, "vatAmount" => vat.to_s, "category" => "S" }

  setup do
    @hub = hubs(:wallonie)
    # Épicerie : 200 € HT à 6 % + 50 € HT à 21 % = 212 + 60,50 = 272,50 € TTC.
    @epicerie = order(id: 551, number: "EDM2026-31", supplier: "Epicerie des Massennes", date: "2026-09-10",
                      excl: 250.00, vat: 22.50, incl: 272.50, groups: [ group(6, 200, 12), group(21, 50, 10.5) ])
  end

  def stage(documents = [ @epicerie ]) = RecommandInbox.sync!(hub: @hub, client: Client.new(documents))

  def invoice = @hub.billit_invoices.cost.find_by!(billit_order_id: "551")

  test "la facture d'achat attend dans la file, avec son fournisseur et sa TVA par taux" do
    report = stage

    assert_equal 1, report.staged.size
    assert_equal 0, @hub.expenses.where(billit_order_id: "551").count
    assert invoice.peppol?
    assert_equal "BE0654820472", invoice.counterparty_vat
    assert_equal "BE", invoice.counterparty_country
    assert_equal "+++012/3623/61525+++", invoice.payment_reference
    assert_equal [ { "rate" => "21", "excl_cents" => 5000, "vat_cents" => 1050 },
                   { "rate" => "6", "excl_cents" => 20_000, "vat_cents" => 1200 } ], invoice.vat_groups
    assert invoice.document.attached?
  end

  test "créer la dépense : les montants et les taux de la facture, une ligne par taux, le fournisseur créé en organisation" do
    stage

    expense = assert_difference -> { @hub.contacts.organisations.count }, 1 do
      invoice.convert!(users(:one))
    end

    assert_equal "multi", expense.vat_rate
    assert_equal [ [ "21", 5000 ], [ "6", 20_000 ] ], expense.lines.order(:vat_rate).map { [ _1.vat_rate, _1.amount_excl_vat_cents ] }.sort_by { -_1.first.to_i }
    assert_equal 25_000, expense.amount_excl_vat_cents
    assert_equal 2250, expense.vat_cents
    assert_equal 27_250, expense.total_incl_vat_cents
    assert_equal "Epicerie des Massennes", expense.supplier_contact.organisation_name
    assert_equal "BE0654820472", expense.supplier_contact.vat_number
    assert_equal "belgium", expense.billing_zone
    assert_equal "paid", expense.status
    assert expense.documents.attached?
    assert_equal "converted", invoice.reload.status
    assert_equal expense, invoice.expense
  end

  test "un fournisseur déjà en contact est retrouvé par son n° de TVA, puis par son nom" do
    by_vat = @hub.contacts.create!(kind: "organisation", organisation_name: "EDM srl", vat_number: "BE0654820472")
    stage

    assert_no_difference -> { @hub.contacts.count } do
      assert_equal by_vat, invoice.convert!(nil).supplier_contact
    end

    by_vat.update!(vat_number: nil, organisation_name: "Épicerie des Massennes")
    other = order(id: 552, number: "EDM2026-32", supplier: "Epicerie des Massennes", date: "2026-09-20",
                  excl: 10.00, vat: 0.60, incl: 10.60, vat_number: nil)
    stage([ other ])
    found = @hub.billit_invoices.find_by!(billit_order_id: "552").convert!(nil).supplier_contact
    assert_equal by_vat, found, "même nom, sans casse ni accents"
  end

  test "rattacher à la dépense née du relevé : le justificatif, le fournisseur et la TVA de la facture" do
    banque = @hub.expenses.create!(name: "Achat carte — Epicerie des Massennes", supplier: "Epicerie des Massennes",
                                   amount_excl_vat_cents: 27_250, vat_rate: "exempt", invoice_date: Date.new(2026, 9, 11),
                                   expense_type: "services_and_goods", status: "paid", payment_date: Date.new(2026, 9, 11),
                                   payment_type: "bank_card")
    stage

    proposition = invoice.propositions.first
    assert_equal banque, proposition.record
    assert proposition.sur?, "montant exact, lendemain de la facture, même fournisseur : #{proposition.score}"
    assert_includes proposition.raisons, I18n.t("administratio.peppol_invoices.raison.sans_justificatif")

    assert_no_difference -> { @hub.expenses.count } do
      invoice.attach_to!(banque, users(:one))
    end

    banque.reload
    assert banque.documents.attached?
    assert_equal "551", banque.billit_order_id
    assert_equal "EDM2026-31", banque.external_ref
    assert_equal "multi", banque.vat_rate
    assert_equal 2250, banque.vat_cents
    assert_equal 27_250, banque.total_incl_vat_cents
    assert_equal "paid", banque.status, "le paiement de la dépense ne bouge pas"
    assert_equal "Epicerie des Massennes", banque.supplier_contact.organisation_name
    assert_equal "attached", invoice.reload.status
    assert_empty stage.staged, "la facture rattachée n'est plus jamais reproposée"
  end

  test "rattacher à une dépense d'un autre montant : le justificatif seulement, ses montants ne bougent pas" do
    proche = @hub.expenses.create!(name: "Epicerie (frais de port en plus)", supplier: "Epicerie des Massennes",
                                   amount_excl_vat_cents: 28_000, vat_rate: "exempt", invoice_date: Date.new(2026, 9, 10),
                                   expense_type: "services_and_goods")
    stage

    proposition = invoice.propositions.first
    assert_equal proche, proposition.record
    assert proposition.approchante?
    assert_not proposition.sur?, "un autre montant n'est jamais sûr"

    invoice.attach_to!(proche, nil)
    proche.reload
    assert_equal "exempt", proche.vat_rate
    assert_equal 28_000, proche.total_incl_vat_cents
    assert proche.documents.attached?
  end

  test "une dépense d'un autre montant chez un autre fournisseur n'est pas proposée ; une dépense déjà liée à une facture non plus" do
    @hub.expenses.create!(name: "Autre", supplier: "Proximus", amount_excl_vat_cents: 28_000, vat_rate: "exempt",
                          invoice_date: Date.new(2026, 9, 10), expense_type: "services_and_goods")
    @hub.expenses.create!(name: "Liée", supplier: "Epicerie des Massennes", amount_excl_vat_cents: 27_250, vat_rate: "exempt",
                          invoice_date: Date.new(2026, 9, 10), expense_type: "services_and_goods", billit_order_id: "999")
    stage

    assert_empty invoice.propositions
  end

  test "une facture de vente ne se rattache pas à une dépense, ni un achat à une recette" do
    stage
    revenue = @hub.revenues.create!(name: "Recette", amount_excl_vat_cents: 27_250, vat_rate: "exempt",
                                    date: Date.new(2026, 9, 10), status: "confirmed")
    assert_raises(ActiveRecord::RecordNotFound) { invoice.attach_to!(revenue, nil) }
    assert invoice.reload.pending?
  end

  test "écarter puis remettre à traiter" do
    stage

    invoice.ignore!(users(:one))
    assert invoice.reload.ignored?
    assert_raises(BillitInvoice::AlreadyProcessed) { invoice.convert!(nil) }
    assert_empty stage.staged, "une facture écartée ne revient pas à la synchro suivante"

    invoice.restore!
    assert invoice.reload.pending?
    assert_nil invoice.processed_by
  end

  test "une TVA nulle chez un fournisseur étranger devient une autoliquidation" do
    google = order(id: 553, number: "GCP-0921", supplier: "Google Ireland", date: "2026-09-02", excl: 3.39, vat: 0, incl: 3.39,
                   vat_number: "IE6388047V", country: "IE", groups: [ group(0, 3.39, 0) ])
    stage([ google ])

    expense = @hub.billit_invoices.find_by!(billit_order_id: "553").convert!(nil)

    assert_equal "intracom", expense.vat_rate
    assert_equal "intra_eu", expense.billing_zone
    assert_equal 339, expense.total_incl_vat_cents
  end
end
