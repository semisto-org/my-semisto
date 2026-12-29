require "test_helper"

# Rapprochement « parfait » (2026-10-20) — le moteur de propositions. Le cas qui
# l'a fait naître : un crédit de 49 € du 21/09/2026, « Caragana vendu aux
# Hortifolies », recevait six anciennes ventes comptoir de 49 € (2025, déjà
# encaissées) en cartes identiques, sans date pour les départager.
class TransactionPropositionsTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @banque = @hub.cash_accounts.create!(name: "Triodos", kind: "bank")
  end

  def credit(montant, date: Date.new(2026, 9, 21), **attrs)
    @banque.transactions.create!(date: date, amount_euros: montant, direction: "in", **attrs)
  end

  def debit(montant, date: Date.new(2026, 9, 21), **attrs)
    @banque.transactions.create!(date: date, amount_euros: montant, direction: "out", **attrs)
  end

  def recette(nom, date:, status: "confirmed", payment_method: "bank_transfer", **attrs)
    @hub.revenues.create!(name: nom, amount_excl_vat_euros: "49", vat_rate: "0", date: date,
                          status: status, payment_method: payment_method,
                          received_at: (status == "received" ? date : nil), **attrs)
  end

  test "une vieille vente déjà encaissée reste une piste faible, et dit pourquoi" do
    tx = credit("49", counterpart: "BRASSEUR - BOMBO", memo: "Caragana vendu aux Hortifolies")
    recette("Vente comptoir · 1× Caragana", date: Date.new(2025, 11, 18), status: "received")

    proposition = tx.propositions.sole
    assert_equal :faible, proposition.niveau
    assert_equal Date.new(2025, 11, 18), proposition.date
    assert_equal 307, proposition.ecart_jours
    assert_includes proposition.raisons, "« caragana » dans la communication"
    assert_includes proposition.alertes, "déjà encaissée le 18/11/2025"
    assert_nil Transaction::Propositions.new(@hub, [ tx ]).evidente(tx)
  end

  test "la pièce récente à encaisser passe devant les anciennes du même montant" do
    tx = credit("49", counterpart: "BRASSEUR - BOMBO", memo: "Caragana vendu aux Hortifolies")
    vieille = recette("Vente comptoir · 1× Caragana", date: Date.new(2025, 11, 18), status: "received")
    recente = recette("Vente Hortifolies · Caragana", date: Date.new(2026, 9, 19))

    propositions = tx.propositions
    assert_equal [ recente, vieille ], propositions.map(&:record)
    assert_equal :sur, propositions.first.niveau
    assert_equal 2, propositions.first.ecart_jours
    assert_equal recente, Transaction::Propositions.new(@hub, [ tx ]).evidente(tx).record
  end

  test "la référence de la facture dans la communication rend la proposition sûre" do
    tx = debit("742,50", date: Date.new(2026, 10, 19), counterpart: "PEPINIERE DEWIT SRL", memo: "Dewit fact 2026-1187")
    bonne = @hub.expenses.create!(name: "Plants fruitiers", supplier: "Pépinière Dewit", external_ref: "2026-1187",
                                  amount_excl_vat_euros: "742,50", vat_rate: "0", status: "processing",
                                  payment_type: "bank_transfer", invoice_date: Date.new(2026, 10, 18))
    autre = @hub.expenses.create!(name: "Sous-traitance plantation", supplier: "Les Jardins de Léo",
                                  amount_excl_vat_euros: "742,50", vat_rate: "0", status: "processing",
                                  payment_type: "bank_transfer", invoice_date: Date.new(2026, 9, 27))

    meilleure, seconde = tx.propositions
    assert_equal bonne, meilleure.record
    assert meilleure.sur?
    assert_includes meilleure.raisons, "n° 2026-1187 dans la communication"
    assert_includes meilleure.raisons, "même contrepartie"
    assert_equal autre, seconde.record
    refute seconde.sur?
  end

  test "une recette encaissée en espèces est signalée" do
    tx = credit("49")
    # Une vente en espèces porte d'habitude son mouvement de caisse ; une reprise
    # d'historique peut l'avoir perdu — elle reste alors proposée, mais signalée.
    recette("Vente comptoir · 1× Caragana", date: Date.new(2026, 9, 21), payment_method: "cash")
      .update_column(:cash_transaction_id, nil)
    proposition = tx.propositions.sole
    assert_includes proposition.alertes, "réglée en espèces"
    refute proposition.sur?
  end

  test "une pièce déjà rapprochée n'est plus proposée" do
    tx = credit("49")
    pris = recette("Déjà prise", date: Date.new(2026, 9, 21))
    credit("49").reconcile_with!(pris)
    assert_empty tx.propositions
  end

  test "les pièces d'un autre hub ne sont jamais proposées" do
    tx = credit("49")
    hubs(:catalunya).revenues.create!(name: "Ailleurs", amount_excl_vat_euros: "49", vat_rate: "0",
                                      date: Date.new(2026, 9, 21), status: "confirmed", payment_method: "bank_transfer")
    assert_empty tx.propositions
  end

  test "deux propositions sûres : aucune n'est évidente" do
    tx = debit("100", counterpart: "Fiduciaire Namur")
    2.times do
      @hub.expenses.create!(name: "Honoraires", supplier: "Fiduciaire Namur", amount_excl_vat_euros: "100", vat_rate: "0",
                            status: "processing", payment_type: "bank_transfer", invoice_date: Date.new(2026, 9, 20))
    end
    assert_equal [ :sur, :sur ], tx.propositions.map(&:niveau)
    assert_nil Transaction::Propositions.new(@hub, [ tx ]).evidente(tx)
  end

  test "une pièce à régler d'un autre montant est proposée si la contrepartie la relie, jamais évidente" do
    tx = debit("389,20", counterpart: "LOXAM NAMUR", memo: "Facture 88412")
    loxam = @hub.expenses.create!(name: "Location mini-pelle", supplier: "Loxam", amount_excl_vat_euros: "400", vat_rate: "0",
                                  status: "processing", payment_type: "bank_transfer", invoice_date: Date.new(2026, 9, 20))
    @hub.expenses.create!(name: "Autre chose", supplier: "Brico", amount_excl_vat_euros: "395", vat_rate: "0",
                          status: "processing", payment_type: "bank_transfer", invoice_date: Date.new(2026, 9, 20))
    proposition = tx.propositions.sole
    assert_equal loxam, proposition.record
    assert proposition.approchante?
    assert_equal 1080, proposition.ecart_cents
    assert_includes proposition.raisons, "montant proche"
    refute proposition.sur?
    assert_nil Transaction::Propositions.new(@hub, [ tx ]).evidente(tx)
  end

  # 2026-10-22 — le paiement de la TVA T2 (356,17 €, « Recettes TVA 2026 ») n'a
  # pas de dépense : il règle la déclaration déposée.
  test "le paiement de la TVA se rapproche de sa déclaration, qui passe payée" do
    declaration = @hub.vat_declarations.create!(structure: structures(:semisto_asbl), year: 2026, quarter: 2,
                                                filed_on: Date.new(2026, 7, 20), balance_cents: 35_617)
    tx = debit("356.17", date: Date.new(2026, 7, 23), counterpart: "Recettes TVA 2026", memo: "101079063165780")

    proposition = tx.propositions.sole
    assert_equal [ :vat_declaration, declaration ], [ proposition.kind, proposition.record ]
    assert_equal "Déclaration TVA T2 2026", proposition.titre
    assert_equal Date.new(2026, 7, 25), proposition.date
    assert proposition.sur?, proposition.raisons.inspect
    assert_equal "VatDeclaration", proposition.document_type
    assert_equal proposition, Transaction::Propositions.new(@hub, [ tx ]).evidente(tx)

    tx.reconcile_with!(declaration)
    assert_equal Date.new(2026, 7, 23), declaration.reload.paid_on
    assert_equal "Déclaration TVA T2 2026", tx.reload.reconciled_document.name
    assert_empty debit("356.17", date: Date.new(2026, 7, 24)).propositions
  end

  test "une restitution de TVA se propose sur un crédit, une déclaration payée plus jamais" do
    restitution = @hub.vat_declarations.create!(structure: structures(:semisto_asbl), year: 2026, quarter: 1,
                                                filed_on: Date.new(2026, 4, 20), balance_cents: -12_000,
                                                restitution_requested: true)
    @hub.vat_declarations.create!(structure: structures(:semisto_asbl), year: 2025, quarter: 4,
                                  filed_on: Date.new(2026, 1, 20), balance_cents: 12_000, paid_on: Date.new(2026, 1, 25))
    assert_equal [ restitution ], credit("120", date: Date.new(2026, 6, 2), counterpart: "SPF Finances TVA").propositions.map(&:record)
    assert_empty debit("120").propositions
  end

  test "une page entière se note sans requête par mouvement" do
    txs = Array.new(5) { |i| credit("49", memo: "Caragana #{i}") }
    5.times { |i| recette("Vente #{i}", date: Date.new(2026, 9, 1 + i)) }
    moteur = Transaction::Propositions.new(@hub, txs)
    requetes = 0
    compteur = ->(*) { requetes += 1 }
    ActiveSupport::Notifications.subscribed(compteur, "sql.active_record") do
      txs.each { moteur.pour(_1) }
    end
    assert_equal 0, requetes
  end

  # 2026-12-04 — un virement direct pour une inscription (sans lien de paiement,
  # donc sans `Payment` en attente) : l'inscription qui doit encore la somme est
  # proposée dès que le nom de la personne est dans la communication.
  def inscription(nom, prenom, tarif_cents:, deja_paye_cents: 0, session: "Focus sur mon jardin-forêt 03/2027")
    admin = users(:one)
    @act ||= @hub.projects.create!(name: session, kind: "academy", creator: admin, status: "active", registration_mode: "open",
                                   training_type: @hub.training_types.create!(name: "Focus #{SecureRandom.hex(2)}", color: "#22C55E"))
    @liste ||= @act.install_tool!(kind: "participant_list", name: "Participants", creator: admin).root_recording
    @tarif ||= {}
    categorie = @tarif[tarif_cents] ||= ParticipantCategory.add_to!(@liste, creator: admin,
                                                                    attributes: { label: "Tarif", price_euros: tarif_cents / 100 }).recordable
    contact = @hub.contacts.create!(kind: "person", first_name: prenom, last_name: nom, email: "#{prenom.downcase}@exemple.org")
    participant = Recording.compose!(bucket: @act, creator: admin, parent: @liste,
      recordable: Participant.new(contact: contact, status: "registered", source: "form", participant_category: categorie)).recordable
    participant.payments.create!(amount_cents: deja_paye_cents, status: "paid", kind: "deposit") if deja_paye_cents.positive?
    participant
  end

  test "le solde exact d'une inscription, nom dans la communication : proposition sûre et évidente" do
    lina = inscription("Delcourt", "Lina", tarif_cents: 98_000, deja_paye_cents: 20_000)
    inscription("Martin", "Paul", tarif_cents: 98_000, deja_paye_cents: 20_000) # même solde, autre nom
    tx = credit("780", date: Date.new(2026, 11, 3), counterpart: "LINA DELCOURT", memo: "lina delcourt-Focus mars 2027")

    proposition = tx.propositions.sole
    assert_equal lina, proposition.record
    assert_equal :inscription, proposition.kind
    assert proposition.sur?
    assert_includes proposition.raisons, "même contrepartie"
    assert_includes proposition.raisons, "solde de l'inscription"
    assert_equal "inscription, 780,00 € dus", proposition.statut
    assert_equal lina, Transaction::Propositions.new(@hub, [ tx ]).evidente(tx).record
  end

  test "le payeur porte un autre nom : la communication suffit" do
    ines = inscription("Verhoeven", "Ines", tarif_cents: 98_000, deja_paye_cents: 20_000)
    tx = credit("780", counterpart: "DUPONT-VERHOEVEN-LAMBERT", memo: "INES VERHOEVEN Focus mars 2027")
    assert_equal [ ines ], tx.propositions.map(&:record)
  end

  test "une tranche plus petite que le solde est un paiement partiel, jamais sûr" do
    tom = inscription("Moreau", "Tom", tarif_cents: 98_000, deja_paye_cents: 10_000)
    tx = credit("440", counterpart: "Tom Moreau", memo: "Tom Moreau - Focus mars 2027")

    proposition = tx.propositions.sole
    assert_equal tom, proposition.record
    assert_equal :probable, proposition.niveau
    assert_includes proposition.raisons, "paiement partiel, 440,00 € resteront dus"
  end

  test "deux inscrit·es dans la contrepartie : seule celle dont prénom et nom sont là est sûre" do
    camille = inscription("Durand", "Camille", tarif_cents: 98_000, deja_paye_cents: 20_000)
    inscription("Collin", "Sarah", tarif_cents: 98_000, deja_paye_cents: 20_000)
    tx = credit("780", counterpart: "DURAND-COLLIN-MARTIN", memo: "CAMILLE DURAND Focus mars 2027")

    meilleure, autre = tx.propositions
    assert meilleure.sur?
    refute autre.sur?
    assert_equal camille, Transaction::Propositions.new(@hub, [ tx ]).evidente(tx).record
  end

  test "sans le nom, ou pour plus que le solde, aucune inscription n'est proposée" do
    inscription("Delcourt", "Lina", tarif_cents: 98_000, deja_paye_cents: 20_000)
    assert_empty credit("780", counterpart: "INCONNU", memo: "Focus mars 2027").propositions
    assert_empty credit("900", counterpart: "LINA DELCOURT", memo: "Focus").propositions
  end

  test "un paiement en attente du même montant n'est pas proposé deux fois" do
    lina = inscription("Delcourt", "Lina", tarif_cents: 98_000, deja_paye_cents: 20_000)
    attente = lina.payments.create!(amount_cents: 78_000, status: "pending", kind: "balance")
    propositions = credit("780", counterpart: "LINA DELCOURT").propositions
    assert_equal [ [ :payment, attente ] ], propositions.map { [ _1.kind, _1.record ] }
  end

  test "encaisser une inscription depuis un virement pose le paiement, la recette, et solde l'inscription" do
    lina = inscription("Delcourt", "Lina", tarif_cents: 98_000, deja_paye_cents: 20_000)
    tx = credit("780", counterpart: "LINA DELCOURT", memo: "lina delcourt-Focus mars 2027")

    assert_difference -> { Payment.count } => 1, -> { Revenue.count } => 1 do
      tx.reconcile_with_registration!(lina)
    end
    paiement = lina.payments.order(:id).last
    assert paiement.paid?
    assert_equal "balance", paiement.kind
    assert_equal "transfer", paiement.payment_method
    assert_equal 0, lina.expected_cents - lina.paid_cents
    assert_equal paiement.amount_cents, tx.reload.reconciled_document.total_incl_vat_cents
    assert_equal @act, tx.reconciled_document.project

    trop = credit("50", counterpart: "LINA DELCOURT")
    assert_raises(ActiveRecord::RecordInvalid) { trop.reconcile_with_registration!(lina) }
  end

  # 2026-12-29: one transfer for a couple's duo and their daughter's seat.
  def family_transfer(euros = "2130")
    @isabelle = inscription("Delvaux", "Isabelle", tarif_cents: 170_000, deja_paye_cents: 15_000)
    @philippe = inscription("Hanssens", "Philippe", tarif_cents: 98_000)
    @philippe.update_columns(pack_seat: true, companion_of_participant_id: @isabelle.id)
    @alice = inscription("Hanssens", "Alice", tarif_cents: 78_000, deja_paye_cents: 20_000)
    @paul = inscription("Martin", "Paul", tarif_cents: 98_000)
    credit(euros, date: Date.new(2026, 11, 18), counterpart: "M ET MME PHILIPPE HANSSENS DELVAUX", memo: "Delvaux hanssens - focus mars 27")
  end

  test "open registrations: the session, the people named first, the companion under who pays" do
    tx = family_transfer
    session = Transaction::OpenRegistrations.new(@hub, tx).sessions.find { _1[:id] == @act.id }
    assert_equal 2, session[:named_count]
    assert_equal [ @alice.id, @isabelle.id, @paul.id ], session[:registrations].pluck(:participant_id)
    isabelle = session[:registrations].second
    assert_equal [ 155_000, [ "Philippe Hanssens" ] ], [ isabelle[:due_cents], isabelle[:companions] ]
    refute session[:registrations].last[:named]
  end

  test "one transfer settles several registrations: a payment each, one revenue, movement reconciled" do
    tx = family_transfer
    @act.update!(vat_rate: 21)
    assert_difference -> { Payment.count } => 2, -> { Revenue.count } => 1 do
      tx.reconcile_with_registrations!([ [ @isabelle, 155_000 ], [ @alice, 58_000 ] ])
    end
    [ @isabelle, @alice ].each { |p| assert_equal p.reload.expected_cents, p.paid_cents }
    assert_equal %w[transfer], [ @isabelle, @alice ].map { _1.payments.order(:id).last.payment_method }.uniq

    revenue = tx.reload.reconciled_document
    assert_equal [ 213_000, "received", "inscription", true, @act ],
                 [ revenue.total_incl_vat_cents, revenue.status, revenue.origine_interne, revenue.registration_income, revenue.project ]
    assert_equal @isabelle.contact, revenue.contact
    assert_includes revenue.name, "Isabelle Delvaux, Alice Hanssens"
    assert_includes revenue.notes.to_plain_text, "Isabelle Delvaux : 1550,00 €"
  end

  test "a shared transfer covers the installments of a payment plan" do
    tx = family_transfer
    plan = PaymentPlan.define!(@alice, [ { label: "Acompte", amount_cents: 20_000 }, { label: "Deux", amount_cents: 30_000 }, { label: "Solde", amount_cents: 28_000 } ])
    tx.reconcile_with_registrations!([ [ @isabelle, 155_000 ], [ @alice, 58_000 ] ])
    assert PaymentPlan.find(plan.id).payment_installments.all?(&:paid?)
    assert_equal 0, @alice.reload.pending_cents
  end

  test "shares that do not add up, exceed a balance or repeat a person write nothing" do
    tx = family_transfer
    {
      shares_total: [ [ @isabelle, 155_000 ] ],
      share_above_due: [ [ @isabelle, 150_000 ], [ @alice, 63_000 ] ],
      share_not_positive: [ [ @isabelle, 155_000 ], [ @alice, 58_000 ], [ @paul, 0 ] ],
      registrations_missing: [ [ @alice, 29_000 ], [ @alice, 29_000 ], [ @isabelle, 155_000 ] ]
    }.each do |reason, shares|
      assert_no_difference -> { Payment.count + Revenue.count } do
        error = assert_raises(ActiveRecord::RecordInvalid) { tx.reload.reconcile_with_registrations!(shares) }
        assert error.record.errors.of_kind?(:base, reason), "#{reason}: #{error.message}"
      end
    end
    refute tx.reload.reconciled?
  end

  test "the same movement is never cashed twice" do
    tx = family_transfer
    twin = Transaction.find(tx.id)
    tx.reconcile_with_registrations!([ [ @isabelle, 155_000 ], [ @alice, 58_000 ] ])
    assert_no_difference -> { Payment.count } do
      assert_raises(ActiveRecord::RecordInvalid) { twin.reconcile_with_registrations!([ [ @paul, 98_000 ] ]) }
    end
  end
end
