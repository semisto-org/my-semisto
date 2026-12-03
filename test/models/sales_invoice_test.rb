require "test_helper"

# 2026-10-27 — les factures de vente émises dans Administratif : numéro pris à
# l'émission seulement (suite continue, sans trou), client figé, recette créée ou
# complétée, PDF produit, et plus rien ne bouge ensuite.
class SalesInvoiceTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @structure = structures(:semisto_asbl)
    @structure.update!(iban: "BE68 5390 0754 7034", address: "Rue de la Forêt 1\n5530 Yvoir", next_invoice_number: 39)
    @client = @hub.contacts.create!(kind: "person", first_name: "Florence", last_name: "Mertens", email: "florence@example.be",
                                    street: "Rue des Saules 4", postal_code: "4000", city: "Liège", country: "BE")
    @user = users(:one)
  end

  def draft(**attrs)
    invoice = @hub.sales_invoices.new({ structure: @structure, contact: @client, title: "Conception de votre jardin-forêt" }.merge(attrs))
    invoice.lines.build(description: "Conception", quantity: 1, unit_price_euros: "1 483,50", vat_rate: "21")
    invoice.save!
    invoice
  end

  test "un brouillon n'a pas de numéro ; ses totaux se calculent par taux" do
    invoice = draft
    invoice.lines.create!(description: "Plants", quantity: "3", unit_price_euros: "10,00", vat_rate: "6")

    invoice.reload.save!
    assert_nil invoice.number
    assert_equal 148_350 + 3_000, invoice.amount_excl_vat_cents
    assert_equal 31_154 + 180, invoice.vat_cents
    assert_equal invoice.amount_excl_vat_cents + invoice.vat_cents, invoice.total_incl_vat_cents
  end

  test "émettre prend le numéro suivant de la structure, fige le client, crée la recette et le PDF" do
    invoice = draft.issue!(@user, on: Date.new(2026, 10, 28))

    assert_equal 39, invoice.number
    assert_equal 40, @structure.reload.next_invoice_number
    assert invoice.issued?
    assert_equal Date.new(2026, 11, 27), invoice.due_date
    assert_equal "Rue des Saules 4", invoice.buyer_street
    assert invoice.pdf.attached?
    assert invoice.pdf.download.start_with?("%PDF")

    revenue = invoice.revenue
    assert_equal 179_504, revenue.total_incl_vat_cents
    assert_equal @client, revenue.contact
    assert_equal "39", revenue.external_ref
    assert revenue.documents.attached?
  end

  test "deux factures émises se suivent, et un brouillon supprimé ne laisse pas de trou" do
    draft.destroy!
    first = draft.issue!(@user)
    second = draft.issue!(@user)
    assert_equal [ 39, 40 ], [ first.number, second.number ]
  end

  test "une émission refusée ne consomme pas de numéro" do
    @client.update!(street: "", vat_number: "BE 0428.643.097") # l'adresse n'est exigée que d'un client avec n° d'entreprise
    invoice = draft
    error = assert_raises(SalesInvoice::NotIssuable) { invoice.issue!(@user) }
    assert_includes error.reasons.join, "adresse"
    assert_equal 39, @structure.reload.next_invoice_number
    assert invoice.reload.draft?
  end

  test "une facture émise ne se modifie ni ne se supprime" do
    invoice = draft.issue!(@user)
    refute invoice.update(title: "Autre chose")
    refute invoice.lines.first.update(unit_price_euros: "1,00")
    refute invoice.destroy
    assert SalesInvoice.exists?(invoice.id)
  end

  test "la facture d'une recette déjà en compta s'y attache sans en changer les montants" do
    revenue = @hub.revenues.create!(name: "Inscription Stripe — Journée pour les pros", amount_excl_vat_cents: 14_050,
                                    vat_rate: "21", date: Date.new(2026, 10, 6), status: "received", received_at: Date.new(2026, 10, 6))
    invoice = @hub.sales_invoices.new(contact: @client).prefill_from(revenue)
    invoice.save!
    assert_equal revenue.total_incl_vat_cents, invoice.total_incl_vat_cents

    invoice.issue!(@user)
    assert_equal revenue, invoice.revenue
    assert_equal 1, @hub.revenues.where(name: revenue.name).count
    assert revenue.reload.documents.attached?
    assert_equal @client, revenue.contact
  end

  test "communication structurée belge" do
    invoice = draft
    invoice.number = 39
    assert_equal "+++000/0000/03939+++", invoice.structured_communication
  end
  # 2026-10-28 (Michael) — « des kits de cartes à 49 € TTC : en HTVA, le total
  # tombe à 48,99 ou 49,01 ». En prix TTC, le TTC se garde au cent près.
  def kits(quantity, unit = "49")
    invoice = @hub.sales_invoices.new(structure: @structure, contact: @client, title: "Kits de cartes", prices_include_vat: true)
    invoice.lines.build(description: "Kit de cartes", quantity: quantity, unit_price_euros: unit, vat_rate: "21")
    invoice.save!
    invoice
  end

  test "en prix TTC, un kit à 49 € fait 49,00 € au total, et trois kits 147,00 €" do
    one = kits(1)
    assert_equal 4_900, one.total_incl_vat_cents
    assert_equal 4_050, one.amount_excl_vat_cents
    assert_equal 850, one.vat_cents

    three = kits(3)
    assert_equal 14_700, three.total_incl_vat_cents
    assert_equal 12_149, three.amount_excl_vat_cents
    assert_equal 12_149, three.lines.first.amount_excl_vat_cents
  end

  test "en prix TTC, la somme des HT des lignes égale la base de chaque taux, au cent" do
    invoice = kits(1)
    invoice.lines.build(description: "Kit de cartes (2)", quantity: 1, unit_price_euros: "49", vat_rate: "21")
    invoice.lines.build(description: "Kit de cartes (3)", quantity: 1, unit_price_euros: "49", vat_rate: "21")
    invoice.lines.build(description: "Plants", quantity: 2, unit_price_euros: "12,50", vat_rate: "6")
    invoice.save!

    assert_equal 14_700 + 2_500, invoice.total_incl_vat_cents
    invoice.vat_breakdown.each do |g|
      group = invoice.lines.select { _1.vat_rate == g[:rate] }
      assert_equal g[:base_cents], group.sum(&:amount_excl_vat_cents), "taux #{g[:rate]}"
    end
    assert_equal({ "21" => [ 12_149, 2_551 ], "6" => [ 2_358, 142 ] },
                 invoice.vat_breakdown.to_h { [ _1[:rate], [ _1[:base_cents], _1[:vat_cents] ] ] })

    reloaded = SalesInvoice.find(invoice.id)
    assert_equal invoice.lines.sort_by(&:id).map(&:amount_excl_vat_cents), reloaded.lines.sort_by(&:id).map(&:net_cents)
  end

  test "en prix TTC, Peppol reçoit un prix unitaire HT tel que quantité × prix = HT de la ligne" do
    line = SalesInvoicePeppol.new(kits(3).issue!(@user)).document[:lines].first
    assert_equal "121.49", line[:netAmount]
    assert_equal "40.496667", line[:netPriceAmount]
    assert_equal "121.49", format("%.2f", (3 * BigDecimal(line[:netPriceAmount])).round(2))

    assert_equal "40.50", SalesInvoicePeppol.new(kits(1).issue!(@user)).document[:lines].first[:netPriceAmount]
  end

  # 2026-11-03 : séparateurs et ordre des lignes (Michael : « des lignes qui ne
  # soient pas des lignes de facture mais des séparateurs avec du texte »).
  test "un séparateur n'a ni montant ni TVA, ne compte dans aucun total et garde son ordre" do
    invoice = @hub.sales_invoices.new(structure: @structure, contact: @client, title: "Jardin-forêt")
    invoice.lines.build(kind: "item", description: "Visite", quantity: 1, unit_price_euros: "60", vat_rate: "21", position: 3)
    invoice.lines.build(kind: "section", description: "Automne", vat_rate: "n'importe", position: 2)
    invoice.lines.build(kind: "item", description: "Plantation", quantity: 2, unit_price_euros: "100", vat_rate: "21", position: 1)
    invoice.lines.build(kind: "section", description: "Printemps", position: 0)
    invoice.save!

    lines = invoice.reload.lines
    assert_equal [ "Printemps", "Plantation", "Automne", "Visite" ], lines.map(&:description)
    assert_equal [ 0, 0 ], lines.select(&:section?).map(&:amount_excl_vat_cents)
    assert_equal 26_000, invoice.amount_excl_vat_cents
    assert_equal 5_460, invoice.vat_cents
    assert_equal [ "21" ], invoice.vat_breakdown.map { _1[:rate] }

    issued = invoice.issue!(@user)
    assert issued.pdf.download.start_with?("%PDF")
    peppol = SalesInvoicePeppol.new(issued).document[:lines]
    assert_equal [ "Plantation", "Visite" ], peppol.map { _1[:name] }
  end

  test "un séparateur sans titre est refusé, et des séparateurs seuls ne s'émettent pas" do
    invoice = @hub.sales_invoices.new(structure: @structure, contact: @client, title: "Vide")
    invoice.lines.build(kind: "section", description: "")
    assert_not invoice.valid?

    invoice.lines.first.description = "Section seule"
    invoice.save!
    assert_includes invoice.issue_blockers, I18n.t("administratio.sales_invoices.blockers.no_lines")
  end

  test "une note de crédit reprend aussi les séparateurs, à leur place" do
    invoice = @hub.sales_invoices.new(structure: @structure, contact: @client, title: "Jardin-forêt")
    invoice.lines.build(kind: "section", description: "Printemps", position: 0)
    invoice.lines.build(description: "Plantation", quantity: 1, unit_price_euros: "100", vat_rate: "21", position: 1)
    invoice.save!
    note = invoice.issue!(@user).build_credit_note(@user)
    note.save!
    assert_equal %w[section item], note.reload.lines.map(&:kind)
    assert_equal 12_100, note.total_incl_vat_cents
  end

  test "repasser une facture en prix HT recalcule depuis le HT" do
    invoice = kits(1)
    invoice.update!(prices_include_vat: false)
    assert_equal 4_900, invoice.amount_excl_vat_cents
    assert_equal 5_929, invoice.total_incl_vat_cents
  end

  # 2026-10-29 — les notes de crédit.
  test "une note de crédit reprend la facture, prend le numéro suivant et crée une recette négative" do
    invoice = draft.issue!(@user, on: Date.new(2026, 10, 28))
    @client.update!(street: "Nouvelle rue 9") # la note garde le client figé de la facture

    note = invoice.build_credit_note(@user)
    note.save!
    assert note.credit_note?
    assert_equal invoice, note.credited_invoice
    assert_equal "Rue des Saules 4", note.buyer[:street]
    assert_equal invoice.total_incl_vat_cents, note.total_incl_vat_cents

    note.issue!(@user, on: Date.new(2026, 10, 29))
    assert_equal 40, note.number
    assert_nil note.due_date
    assert_nil note.structured_communication
    assert_equal(-179_504, note.revenue.total_incl_vat_cents)
    assert_equal(-148_350, note.revenue.amount_excl_vat_cents)
    assert_equal 0, invoice.reload.creditable_cents
    assert_equal "note-de-credit-40.pdf", note.pdf_filename
    assert note.pdf.download.start_with?("%PDF")
  end

  test "une note de crédit partielle, multi-taux, ventile sa recette négative par taux" do
    invoice = draft
    invoice.lines.create!(description: "Plants", quantity: "3", unit_price_euros: "10,00", vat_rate: "6")
    invoice.reload.save!
    invoice.issue!(@user)

    note = invoice.build_credit_note(@user)
    note.lines.first.quantity = "0.5"
    note.save!
    note.issue!(@user)
    lines = note.revenue.lines.sort_by(&:vat_rate)
    assert_equal [ -74_175, -3_000 ].sort, lines.map(&:amount_excl_vat_cents).sort
    assert_operator invoice.reload.creditable_cents, :>, 0
  end

  test "une note de crédit ne dépasse pas ce qui reste à créditer, et ne se crédite pas elle-même" do
    invoice = draft.issue!(@user)
    invoice.build_credit_note(@user).tap(&:save!).issue!(@user)

    second = invoice.build_credit_note(@user)
    second.save!
    error = assert_raises(SalesInvoice::NotIssuable) { second.issue!(@user) }
    assert_includes error.reasons.join, "reste à créditer"
    assert_raises(ArgumentError) { invoice.credit_notes.issued.first.build_credit_note(@user) }
    assert_raises(ArgumentError) { draft.build_credit_note(@user) }
  end

  test "une note de crédit part sur Peppol comme creditNote, citant sa facture, sans moyen de paiement" do
    invoice = draft.issue!(@user, on: Date.new(2026, 10, 28))
    note = invoice.build_credit_note(@user).tap(&:save!).issue!(@user)
    peppol = SalesInvoicePeppol.new(note)
    assert_equal "creditNote", peppol.document_type
    doc = peppol.document
    assert_equal "40", doc[:creditNoteNumber]
    assert_equal [ { id: "39", issueDate: "2026-10-28" } ], doc[:invoiceReferences]
    assert_nil doc[:paymentMeans]
    assert_nil doc[:dueDate]
  end

  # 2026-11-03 — Michael : « parfois je n'ai pas l'adresse du client ». Un
  # particulier (sans n° de TVA) s'émet sans adresse ; une entreprise non.
  test "l'adresse n'est exigée que d'un client avec un n° d'entreprise" do
    no_address = I18n.t("administratio.sales_invoices.blockers.no_address")
    @client.update!(street: "", postal_code: "", city: "")
    assert_not_includes draft.issue_blockers, no_address

    company = @hub.contacts.create!(kind: "organisation", organisation_name: "Commune de Gesves", vat_number: "BE 0428.643.097")
    assert_includes draft(contact: company).issue_blockers, no_address
  end

  # 2026-12-01 : déduire un acompte déjà facturé (exemple inventé : facture de
  # solde, acompte HT à 21 % facturé ailleurs).
  def acompte_revenue(**attrs)
    @hub.revenues.create!({ name: "Acompte conception (exemple)", category: "Prestations de services", structure: @structure,
                            contact: @client, date: Date.new(2026, 3, 14), status: "received", vat_rate: "21",
                            amount_excl_vat_cents: 175_000, vat_cents: 36_750, total_incl_vat_cents: 211_750,
                            external_ref: "EX-0117", preserve_totals: true }.merge(attrs))
  end

  test "un acompte déduit se retranche à son taux : la TVA ne porte que sur le solde" do
    invoice = draft
    invoice.lines.build(SalesInvoice.advance_lines_for(acompte_revenue).first)
    invoice.save!

    line = invoice.lines.find(&:advance?)
    assert_equal "Acompte déjà facturé : facture n° EX-0117 du 14/03/2026", line.description
    assert_equal(-175_000, line.amount_excl_vat_cents)
    assert_equal 148_350 - 175_000, invoice.reload.amount_excl_vat_cents
    assert_includes invoice.issue_blockers, I18n.t("administratio.sales_invoices.blockers.advance_exceeds")

    invoice.lines.reject(&:advance?).first.update!(unit_price_euros: "3 000,00")
    invoice.reload.save!
    assert_equal 125_000, invoice.amount_excl_vat_cents
    assert_equal 26_250, invoice.vat_cents
    assert_empty invoice.issue_blockers
  end

  test "un acompte voyage sur Peppol en quantité négative, et cite la facture d'acompte émise ici" do
    acompte = draft(title: "Acompte").issue!(@user, on: Date.new(2026, 11, 2))
    final = draft(title: "Solde")
    final.lines.first.update!(unit_price_euros: "5 000,00")
    SalesInvoice.advance_lines_for(acompte.revenue).each { final.lines.build(_1) }
    final.save!
    final.issue!(@user)

    doc = SalesInvoicePeppol.new(final).document
    advance = doc[:lines].last
    assert_equal "-1.000", advance[:quantity]
    assert_equal "1483.50", advance[:netPriceAmount]
    assert_equal "-1483.50", advance[:netAmount]
    assert_equal "3516.50", doc[:totals][:taxExclusiveAmount]
    assert_equal [ { id: acompte.reference, issueDate: "2026-11-02" } ], doc[:invoiceReferences]
    assert_match "facture n° #{acompte.reference}", final.lines.last.description
    assert_equal 351_650, final.revenue.amount_excl_vat_cents
    assert SalesInvoicePdf.new(final).render.start_with?("%PDF")
  end

  test "en prix TTC, l'acompte se retranche au TTC ; dupliquer ne reprend pas l'acompte" do
    invoice = draft(prices_include_vat: true)
    invoice.lines.first.update!(unit_price_euros: "4 000,00")
    invoice.lines.build(SalesInvoice.advance_lines_for(acompte_revenue, prices_include_vat: true).first)
    invoice.save!
    assert_equal 400_000 - 211_750, invoice.reload.total_incl_vat_cents

    copy = invoice.duplicata(@user)
    assert copy.lines.none?(&:advance?)
  end

  test "une recette d'un autre hub ne se cite pas comme acompte" do
    other = hubs(:wallonie) == Hub.first ? Hub.second : Hub.first
    skip "un seul hub en fixture" unless other && other != @hub
    foreign = other.revenues.new(name: "x", category: "Prestations de services", structure: other.structures.first || @structure)
    invoice = draft
    line = invoice.lines.build(kind: "advance", description: "Acompte", quantity: 1, unit_price_cents: 100, vat_rate: "21")
    line.advance_revenue = foreign
    foreign.hub_id = other.id
    refute line.valid?
  end

  # Relecture compta #83 : un acompte ne se déduit qu'une fois (en tout ou en
  # parties), une note de crédit le rend déductible, et il reste au client.
  test "un acompte déjà déduit par une facture émise ne se déduit pas une seconde fois" do
    acompte = acompte_revenue(amount_excl_vat_cents: 50_000, vat_cents: 10_500, total_incl_vat_cents: 60_500)
    premiere = draft
    SalesInvoice.advance_lines_for(acompte).each { premiere.lines.build(_1) }
    premiere.save!
    premiere.issue!(@user)
    assert_not_includes SalesInvoice.advance_candidates(@hub, @client.id).map(&:id), acompte.id, "plus rien à déduire"
    assert_empty SalesInvoice.advance_lines_for(acompte)

    seconde = draft
    seconde.lines.build(kind: "advance", description: "Acompte", quantity: 1, unit_price_cents: 50_000, vat_rate: "21", advance_revenue: acompte)
    seconde.save!
    assert_includes seconde.issue_blockers, I18n.t("administratio.sales_invoices.blockers.advance_already_deducted")
    assert_raises(SalesInvoice::NotIssuable) { seconde.issue!(@user) }
    assert_nil seconde.reload.number

    # La note de crédit sur la première rend l'acompte déductible.
    premiere.build_credit_note(@user).tap(&:save!).issue!(@user)
    assert_includes SalesInvoice.advance_candidates(@hub, @client.id).map(&:id), acompte.id
    assert_empty seconde.reload.issue_blockers
  end

  # Relecture compta #83 : le reste se filtre AVANT la limite, sinon des
  # acomptes récents déjà déduits cacheraient un plus ancien encore à déduire.
  test "les acomptes proposés : ceux qui ont un reste, même au-delà des plus récents" do
    ancien = acompte_revenue(date: Date.new(2026, 2, 1), amount_excl_vat_cents: 30_000, vat_cents: 6_300, total_incl_vat_cents: 36_300)
    recent = acompte_revenue(date: Date.new(2026, 4, 1), external_ref: "EX-0118", amount_excl_vat_cents: 50_000, vat_cents: 10_500, total_incl_vat_cents: 60_500)
    premiere = draft
    SalesInvoice.advance_lines_for(recent).each { premiere.lines.build(_1) }
    premiere.save!
    premiere.issue!(@user)
    limite, paquet = SalesInvoice::ADVANCE_LIMIT, SalesInvoice::ADVANCE_BATCH
    silence_warnings { SalesInvoice.const_set(:ADVANCE_LIMIT, 1); SalesInvoice.const_set(:ADVANCE_BATCH, 1) }
    candidats = SalesInvoice.advance_candidates(@hub, @client.id).map(&:id)
    assert_includes candidats, ancien.id
    assert_not_includes candidats, recent.id
    assert_equal 1, candidats.size
  ensure
    silence_warnings { SalesInvoice.const_set(:ADVANCE_LIMIT, limite); SalesInvoice.const_set(:ADVANCE_BATCH, paquet) } if limite
  end

  test "une déduction partielle laisse le reste à déduire, et deux lignes d'un même brouillon comptent ensemble" do
    acompte = acompte_revenue(amount_excl_vat_cents: 50_000, vat_cents: 10_500, total_incl_vat_cents: 60_500)
    premiere = draft
    premiere.lines.build(kind: "advance", description: "Acompte (partie)", quantity: 1, unit_price_cents: 20_000, vat_rate: "21", advance_revenue: acompte)
    premiere.save!
    premiere.issue!(@user)
    assert_equal [ 30_000 ], SalesInvoice.advance_lines_for(acompte).map { _1[:unit_price_cents] }

    seconde = draft
    2.times { seconde.lines.build(kind: "advance", description: "Acompte", quantity: 1, unit_price_cents: 20_000, vat_rate: "21", advance_revenue: acompte) }
    seconde.save!
    assert_includes seconde.issue_blockers, I18n.t("administratio.sales_invoices.blockers.advance_already_deducted")
    seconde.lines.select(&:advance?).last.destroy!
    assert_empty seconde.reload.issue_blockers
  end

  test "l'acompte d'un autre client, ou une recette inconnue, ne se cite pas" do
    autre = @hub.contacts.create!(kind: "person", first_name: "Autre", last_name: "Client", email: "autre.client@exemple.org")
    acompte = acompte_revenue(contact: autre)
    line = draft.lines.build(kind: "advance", description: "Acompte", quantity: 1, unit_price_cents: 100, vat_rate: "21", advance_revenue: acompte)
    assert_not line.valid?
    assert line.errors.added?(:advance_revenue, :invalid)

    inconnue = draft.lines.build(kind: "advance", description: "Acompte", quantity: 1, unit_price_cents: 100, vat_rate: "21",
                                 advance_revenue_id: Revenue.maximum(:id).to_i + 1000)
    assert_not inconnue.valid?
    assert inconnue.errors.added?(:advance_revenue, :invalid)
  end

  test "une recette citée comme acompte ne se supprime pas" do
    acompte = acompte_revenue
    invoice = draft
    invoice.lines.build(SalesInvoice.advance_lines_for(acompte).first)
    invoice.save!
    assert_not acompte.destroy
    assert acompte.errors[:base].any?
    assert Revenue.exists?(acompte.id)
  end

  # Relecture compta #81 : le prix d'une ligne se lit par `MontantSaisi`.
  test "le prix d'une ligne se lit comme à l'écran, deux décimales au plus, jamais 0 ni 1,23 € par défaut" do
    { "1 234,56" => 123_456, "1.234,56" => 123_456, "12 €" => 1_200, "0,5" => 50, 12.5 => 1_250 }.each do |saisie, cents|
      line = SalesInvoiceLine.new(unit_price_euros: saisie)
      assert_equal cents, line.unit_price_cents, saisie.inspect
    end

    invoice = draft
    line = invoice.lines.first
    [ "1.234", "12,345", "douze" ].each do |saisie|
      line.unit_price_euros = saisie
      assert_not line.valid?, saisie
      assert line.errors.added?(:unit_price_euros, :montant_illisible), saisie
      assert_equal 148_350, line.unit_price_cents, "l'ancien prix reste (#{saisie})"
    end
    assert_raises(ActiveRecord::RecordInvalid) { line.save! }
    assert_equal 148_350, line.reload.unit_price_cents

    neuve = @hub.sales_invoices.new(structure: @structure, contact: @client, title: "Plants")
    neuve.lines.build(description: "Plants", quantity: 1, unit_price_euros: "1.234", vat_rate: "21")
    assert_not neuve.save
    assert neuve.errors.details.values.flatten.any? { _1[:error] == :montant_illisible }
  end

  test "un exercice clôturé bloque l'émission, dans la liste partagée par l'écran et l'API" do
    exercice = @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    exercice.update_column(:status, "closed")
    invoice = draft(issue_date: Date.new(2025, 12, 20))
    assert_includes invoice.issue_blocker_entries.map(&:first), "fiscal_year_closed"
    assert_raises(SalesInvoice::NotIssuable) { invoice.issue!(@user) }
    assert_equal [ nil, 39 ], [ invoice.reload.number, @structure.reload.next_invoice_number ]

    # Sans date sur le brouillon, c'est la date d'émission prévue qui compte.
    sans_date = draft
    assert_includes sans_date.issue_blocker_entries(on: Date.new(2025, 6, 1)).map(&:first), "fiscal_year_closed"
    assert_not_includes sans_date.issue_blocker_entries.map(&:first), "fiscal_year_closed"
  end

  test "la numérotation suit les dates : pas d'émission avant la dernière facture émise par la structure" do
    draft.issue!(@user, on: Date.new(2026, 11, 20))
    avant = draft(issue_date: Date.new(2026, 11, 10))
    assert_includes avant.issue_blocker_entries.map(&:first), "date_anterieure"
    erreur = assert_raises(SalesInvoice::NotIssuable) { avant.issue!(@user) }
    assert_match(/20\/11\/2026/, erreur.reasons.join)
    assert_nil avant.reload.number

    # Une date sur le brouillon ou passée à l'émission : le même contrôle.
    assert_raises(SalesInvoice::NotIssuable) { draft.issue!(@user, on: Date.new(2026, 11, 19)) }
    assert_equal 40, draft(issue_date: Date.new(2026, 11, 20)).issue!(@user).number
    assert_equal 41, draft.issue!(@user, on: Date.new(2026, 11, 25)).number

    # Pas de date future : elle bloquerait toute la suite jusqu'à ce jour-là.
    futur = draft(issue_date: Date.current + 1)
    assert_includes futur.issue_blocker_entries.map(&:first), "date_future"
    assert_raises(SalesInvoice::NotIssuable) { futur.issue!(@user) }
    assert_raises(SalesInvoice::NotIssuable) { draft.issue!(@user, on: Date.current + 3) }
    assert_not_includes draft(issue_date: Date.current).issue_blocker_entries.map(&:first), "date_future"

    # Une autre structure a sa propre suite.
    autre = Structure.create!(hub: @hub, name: "Structure exemple", iban: "BE68 5390 0754 7034", address: "Rue 1\n5000 Namur", next_invoice_number: 1)
    assert_not_includes draft(structure: autre, issue_date: Date.new(2026, 1, 5)).issue_blocker_entries.map(&:first), "date_anterieure"
  end
end
