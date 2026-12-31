require "test_helper"

# Listing clients annuel (audit comptable, priorité 5) — qui entre dans le
# listing, pour quel montant, et le fichier XML d'Intervat.
class ClientListingTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @structure = structures(:semisto_asbl)
    @structure.update!(address: "Rue du Bocage 12\n5530 Yvoir")
    @municipality = @hub.contacts.create!(kind: "organisation", organisation_name: "Commune d'Essai", vat_number: "BE0412345614")
    @closed = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme Essai", vat_number: "BE0800000075")
    @asso = @hub.contacts.create!(kind: "organisation", organisation_name: "Asso sans numéro")
    @french = @hub.contacts.create!(kind: "organisation", organisation_name: "SARL Lyon", vat_number: "FR12345678901")
    @particular = @hub.contacts.create!(kind: "person", first_name: "Paule", last_name: "Essai")

    revenue = ->(contact, ht, rate, date: Date.new(2025, 5, 10), **extra) do
      @hub.revenues.create!(name: "Prestation #{contact&.display_name}", amount_excl_vat_euros: ht.to_s, vat_rate: rate,
                            status: "received", date: date, contact: contact, structure: @structure, **extra)
    end
    revenue.(@municipality, 1000, "21")
    revenue.(@municipality, 200, "6")
    revenue.(@municipality, 500, "exempt")                       # article 44 : hors listing
    revenue.(@municipality, 40, "exempt", legal_rubric: "cotisations")
    revenue.(@municipality, 9999, "21", date: Date.new(2026, 1, 5)) # autre année
    revenue.(@closed, 200, "21")                              # sous le seuil de 250 €
    revenue.(@asso, 300, "21")                               # à compléter
    revenue.(@french, 800, "intracom")                     # pas un client belge
    revenue.(@particular, 400, "21")                        # un particulier
    @listing = ClientListing.new(@hub, 2025, structure: @structure)
  end

  test "un client assujetti belge, à partir de 250 € HTVA de recettes taxées" do
    assert_equal [ "BE0412345614" ], @listing.clients.map(&:vat_number)
    municipality = @listing.clients.first
    assert_equal 120_000, municipality.turnover_cents
    assert_equal 21_000 + 1_200, municipality.vat_cents
    assert_equal [ "BE0800000075" ], @listing.below_threshold.map(&:vat_number)
    assert_not @listing.nihil?
    assert_equal Date.new(2026, 3, 31), @listing.due_on
  end

  test "à compléter : l'organisation sans n° de TVA, pas le particulier ni l'étranger" do
    assert_equal [ "Asso sans numéro" ], @listing.missing.map(&:label)
    assert_equal 30_000, @listing.missing.first.turnover_cents

    @asso.update!(vat_number: "BE0207362937")
    listing = ClientListing.new(@hub, 2025, structure: @structure)
    assert_equal %w[BE0412345614 BE0207362937], listing.clients.map(&:vat_number)
    assert_empty listing.missing
  end

  test "une note de crédit diminue le montant du client" do
    credit = @hub.revenues.new(name: "Avoir", vat_rate: "21", status: "received", date: Date.new(2025, 6, 1),
                               contact: @municipality, structure: @structure)
    credit.preserve_totals = true
    credit.amount_excl_vat_cents = -100_00
    credit.vat_cents = -21_00
    credit.total_incl_vat_cents = -121_00
    credit.save!
    assert_equal 110_000, ClientListing.new(@hub, 2025, structure: @structure).clients.first.turnover_cents
  end

  test "le fichier XML suit le schéma ClientListingConsignment" do
    assert @listing.ready?
    doc = Nokogiri::XML(@listing.to_xml)
    ns = { "ns2" => ClientListing::NS, "c" => ClientListing::NS_COMMON }
    listing = doc.at_xpath("/ns2:ClientListingConsignment/ns2:ClientListing", ns)
    assert_equal "1", listing["ClientsNbr"]
    assert_equal "1200.00", listing["TurnOverSum"]
    assert_equal "222.00", listing["VATAmountSum"]
    assert_equal "07906316572025", listing["DeclarantReference"]
    assert_equal "0790631657", doc.at_xpath("//ns2:Declarant/c:VATNumber", ns).text
    assert_equal "5530", doc.at_xpath("//ns2:Declarant/c:PostCode", ns).text
    assert_equal "2025", doc.at_xpath("//ns2:Period", ns).text
    client = doc.at_xpath("//ns2:Client", ns)
    assert_equal "0412345614", client.at_xpath("ns2:CompanyVATNumber", ns).text
    assert_equal "BE", client.at_xpath("ns2:CompanyVATNumber", ns)["issuedBy"]
    assert_equal "1200.00", client.at_xpath("ns2:TurnOver", ns).text
  end

  test "aucun client : néant, et la déclaration du 4e trimestre le dit" do
    listing = ClientListing.new(@hub, 2024, structure: @structure)
    assert listing.nihil?
    assert_equal [ :nihil ], listing.blockers

    q4 = VatReturn.new(@hub, VatReturn::Quarter.new(2024, 4), structure: @structure)
    assert_includes VatReturnIntervat.new(q4).to_xml, "<ClientListingNihil>YES</ClientListingNihil>"
    q4_2025 = VatReturn.new(@hub, VatReturn::Quarter.new(2025, 4), structure: @structure)
    assert_includes VatReturnIntervat.new(q4_2025).to_xml, "<ClientListingNihil>NO</ClientListingNihil>"
    q3 = VatReturn.new(@hub, VatReturn::Quarter.new(2025, 3), structure: @structure)
    assert_not_includes VatReturnIntervat.new(q3).to_xml, "ClientListingNihil"
  end
end
