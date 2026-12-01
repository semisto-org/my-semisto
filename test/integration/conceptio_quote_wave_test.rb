require "test_helper"

# VAGUE DEVIS — les neuf réponses de Michael du 2026-08-12, tenues une par une.
#
#   1. ce qui part au porteur : un courriel avec un lien vers sa page
#   2. l'accord se prend des DEUX côtés
#   3. le plant se chiffre au prix du lot pépinière × 1,5
#   5. TVA 21 % par défaut     6. validité 60 jours     7. acompte 50 %
#   8. émetteur = Semisto ASBL, CGV, paiement 30 jours, coordonnées
#   9. pas de numérotation — le titre et la version suffisent
#
# Le fil rouge : un devis qui sort de Terranova doit être un DOCUMENT — qui
# l'émet, à quel prix, valable jusqu'à quand, payable comment — et il doit
# arriver chez quelqu'un.
class ConceptioQuoteWaveTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Les Griants", kind: "design", creator: @user, access: "all_access")

    @structure = Structure.default_for(@hub) ||
                 @hub.structures.create!(name: "Semisto ASBL", default: true)
    @structure.update!(name: "Semisto ASBL", enterprise_number: "0790.631.657",
                       address: "Rue des Griants 4\n5530 Yvoir\nBelgique",
                       email: "info@semisto.org", phone: "+32 470 12 34 56",
                       iban: "BE00 0000 0000 0000",
                       terms_url: "https://www.semisto.org/fr/conditions-generales")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def compose(recordable, parent: nil, title: nil)
    Recording.compose!(bucket: @design, creator: @user, parent: parent, recordable: recordable, title: title)
  end

  def create_quote(lines: [ { description: "Plants", quantity: "10", unit_price: "12,00" } ])
    params = { title: "Devis Griants" }
    lines.each_with_index { |line, i| params["lines"] = (params["lines"] || {}).merge(i.to_s => line) }
    post project_quotes_path(@design), params: params
    Recording.where(recordable_type: "Quote").order(:id).last
  end

  # ── Réponse 3 : le prix du plant ─────────────────────────────────────────
  test "a plant is priced at the nursery lot price times the coefficient" do
    species = Plant::Species.create!(latin_name: "Corylus avellana", common_names_fr: "Noisetier")
    variety = Plant::Variety.create!(latin_name: "Halle", species: species)
    item = PaletteItem.new(name: "Corylus avellana 'Halle'", common_name: "Noisetier",
                           strata: "shrub", variety: variety, quantity: 20)
    compose(item, title: "Noisetier")
    site = Nursery::Site.create!(hub: @hub, name: "Pépinière-école")
    Nursery::StockBatch.create!(site: site, variety: variety, species: species, status: "available",
                                available_quantity: 40, price_cents: 800, quantity: 40)

    get new_project_quote_path(@design, from: "palette")

    assert_response :success
    # 8,00 € le lot, coefficient 1,5 → 12,00 € le plant.
    assert_select "[data-testid=proposed-lines] input[value='12,00']"
    assert_select "[data-testid=price-origin-0]", text: /8,00.*1,5/
    assert_select "[data-testid=price-coefficient-note]", text: /1,5/
  end

  test "a price typed in the palette always wins over the nursery" do
    species = Plant::Species.create!(latin_name: "Malus domestica")
    variety = Plant::Variety.create!(latin_name: "Reinette", species: species)
    compose(PaletteItem.new(name: "Malus domestica 'Reinette'", common_name: "Pommier", strata: "canopy",
                            variety: variety, quantity: 3, unit_price_cents: 4500), title: "Pommier")
    site = Nursery::Site.create!(hub: @hub, name: "Pépinière-école")
    Nursery::StockBatch.create!(site: site, variety: variety, species: species, status: "available",
                                available_quantity: 10, price_cents: 800, quantity: 10)

    get new_project_quote_path(@design, from: "palette")

    assert_select "[data-testid=proposed-lines] input[value='45,00']"
    assert_select "[data-testid=price-origin-0]", text: /saisi/
  end

  test "the coefficient is the hub's, and it is bounded" do
    ConceptioSettings.store!(@hub, { "price_coefficient" => "2" })
    pricing = QuotePricing.new(hub: @hub.reload,
                               availability: { 7 => NurseryAvailability::Entry.new(status: "in_stock", quantity: 1, fresh_at: Time.current, price_cents: 1000) })
    item = PaletteItem.new(name: "X", strata: "shrub")
    item.define_singleton_method(:id) { 7 }

    assert_equal 2000, pricing.for(item).cents

    ConceptioSettings.store!(@hub, { "price_coefficient" => "99" })
    assert_equal 10.0, ConceptioSettings.price_coefficient(@hub.reload), "un coefficient délirant est borné"
  end

  # ── Réponses 5, 6, 7, 9 : les termes ─────────────────────────────────────
  test "a new quote carries 21 % VAT, 60 days of validity and a 50 % deposit" do
    recording = create_quote
    quote = recording.recordable

    assert_equal "21", quote.vat_rate
    assert_equal Date.current + 60, quote.valid_until
    assert_equal 50, quote.deposit_percent
    # 10 × 12 € = 120 € HT → 145,20 € TTC → acompte 72,60 €
    assert_equal 12_000, quote.subtotal_cents
    assert_equal 14_520, quote.total_cents
    assert_equal 7_260, quote.deposit_cents
  end

  test "the hub can change the terms, and a written quote keeps its own" do
    ancien = create_quote
    ConceptioSettings.store!(@hub, { "validity_days" => "30", "deposit_percent" => "20" })

    nouveau = create_quote

    assert_equal 50, ancien.reload.recordable.reload.deposit_percent, "un devis écrit garde SES termes"
    assert_equal 20, nouveau.recordable.deposit_percent
    assert_equal Date.current + 30, nouveau.recordable.valid_until
  end

  test "a new version inherits the deposit of the one it replaces" do
    recording = create_quote
    post new_version_project_quote_path(@design, recording)

    suivant = Recording.where(recordable_type: "Quote").order(:id).last
    assert_equal 2, suivant.recordable.version
    assert_equal 50, suivant.recordable.deposit_percent
  end

  test "a quote is identified by its title and version — never by a number" do
    recording = create_quote

    get project_quote_path(@design, recording)

    assert_select "h1", text: "Devis Griants"
    assert_select "[data-testid=quote-status]"
    assert_select "body", { text: /N° de devis|Numéro de devis/, count: 0 },
                  "réponse 9 : pas de numérotation"
  end

  # ── Réponse 8 : l'émetteur ───────────────────────────────────────────────
  test "the quote carries the issuing structure, its terms and its CGV" do
    recording = create_quote

    get project_quote_path(@design, recording)

    assert_select "[data-testid=quote-issuer]" do
      assert_select "span", text: "Semisto ASBL"
      assert_select "span", text: "BCE 0790.631.657"
      assert_select "span", text: "5530 Yvoir"
      assert_select "span", text: "info@semisto.org"
    end
    assert_select "[data-testid=quote-terms]", text: /30 jours/
    assert_select "[data-testid=quote-terms]", text: /BE00 0000 0000 0000/
    assert_select "[data-testid=quote-terms-url][href=?]", "https://www.semisto.org/fr/conditions-generales"
    assert_select "[data-testid=quote-deposit]", text: /72,60/
  end

  test "an incomplete issuer is named before the quote goes out" do
    @structure.update!(iban: "", address: "")
    recording = create_quote

    get project_quote_path(@design, recording)

    assert_select "[data-testid=quote-gaps]", text: /IBAN/
    assert_select "[data-testid=quote-gaps]", text: /adresse/
    assert_select "[data-testid=quote-gaps-structures]"
  end

  # ── Réponse 1 : le courriel au porteur ───────────────────────────────────
  test "sending mails the holder a link to his own page" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Jean", last_name: "Dupont", email: "jean@example.org")
    member = Member.for_email!("jean@example.org", name: "Jean Dupont")
    contact.update!(member: member)
    ProjectHolder.create!(project: @design, contact: contact, primary: true)
    recording = create_quote

    assert_enqueued_emails 1 do
      patch project_quote_path(@design, recording), params: { transition: "send" }
    end

    assert_equal "sent", recording.reload.recordable.reload.status
    assert_equal 1, Event.where(bucket_id: @design.id, action: "quote_sent").count

    mail = ConceptioMailer.quote_to_holder(recording, @design.project_holders.first)
    assert_equal [ "jean@example.org" ], mail.to
    assert_match "Les Griants", mail.subject
    # `decoded` et non `encoded` : le quoted-printable coupe les longues URL
    # avec des « = » de continuation, et une assertion sur le brut mesurerait
    # l'encodage plutôt que le contenu.
    corps = mail.text_part.decoded
    assert_match "145,20", corps, "le total y est"
    assert_match "72,60", corps, "l'acompte aussi"
    assert_match "/auth/verify", corps, "et le lien un-clic vers sa page"
    assert_match "%2Fdesigns%2F#{@design.id}", corps, "qui pointe SA page"
    assert_match "Semisto ASBL", corps, "et l'émetteur signe"
  end

  # #1176 (ISC-1104) — LE DEVIS EST UNE SORTIE DE L'APPLICATION. Le porteur lit
  # « Bonjour Arnaud Girardin », jamais « Bonjour Arnaud GIRARDIN ». Ce test
  # redevient rouge si le gabarit repasse à `display_name`.
  test "ISC-1104 — le courriel de devis salue le porteur en casse civile" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Arnaud", last_name: "Girardin",
                                    email: "arnaud@example.org")
    ProjectHolder.create!(project: @design, contact: contact, primary: true)
    recording = create_quote

    corps = ConceptioMailer.quote_to_holder(recording, @design.project_holders.first).text_part.decoded

    assert_match "Arnaud Girardin", corps
    assert_no_match(/GIRARDIN/, corps, "un devis qui crie le nom du client n'est pas un devis")
  end

  test "a brand-new client gets his identity linked at send time — or the link would be missing" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Claire", last_name: "Desmet",
                                    email: "claire@example.org")
    ProjectHolder.create!(project: @design, contact: contact, primary: true)
    assert_nil contact.member_id, "un contact du CRM n'a pas de compte membre par défaut"
    recording = create_quote

    patch project_quote_path(@design, recording), params: { transition: "send" }

    # Sans ce rapprochement, le courriel partait SANS lien vers sa page et la
    # porte du portail (qui se résout par `contacts.member_id`) restait fermée.
    member = contact.reload.member
    assert_not_nil member, "l'envoi rapproche le contact d'une identité membre"
    assert_not member.asbl_member?, "…sans pour autant l'adhérer à l'association"
    assert member.design_holder?

    mail = ConceptioMailer.quote_to_holder(recording, @design.project_holders.first)
    assert_match "/auth/verify", mail.text_part.decoded
  end

  test "without a holder the send says so instead of pretending" do
    recording = create_quote

    assert_no_enqueued_emails do
      patch project_quote_path(@design, recording), params: { transition: "send" }
    end

    assert_equal "sent", recording.reload.recordable.reload.status, "le devis peut être remis à la main"
    assert_match "porteur", flash[:alert]
  end

  # ── Réponse 2 : l'acceptation des deux côtés ─────────────────────────────
  test "the team can record an agreement received elsewhere" do
    recording = create_quote

    assert_difference -> { Revenue.count }, 1 do
      patch project_quote_path(@design, recording), params: { transition: "accept" }
    end

    quote = recording.reload.recordable.reload
    assert quote.accepted?
    assert_equal "team", quote.accepted_via
    assert_equal Date.current, quote.accepted_on
    assert_equal 12_000, Revenue.find(quote.revenue_id).amount_excl_vat_cents
  end

  test "accepting twice never bills twice" do
    recording = create_quote
    patch project_quote_path(@design, recording), params: { transition: "accept" }

    assert_no_difference -> { Revenue.count } do
      patch project_quote_path(@design, recording), params: { transition: "accept" }
    end
  end

  test "an accepted quote is frozen — its lines no longer move" do
    recording = create_quote
    patch project_quote_path(@design, recording), params: { transition: "accept" }
    line = recording.reload.recordable.line_recordings.first

    patch project_quote_line_path(@design, recording, line), params: { unit_price: "999" }

    assert_equal 1_200, line.reload.recordable.reload.unit_price_cents
  end
end
