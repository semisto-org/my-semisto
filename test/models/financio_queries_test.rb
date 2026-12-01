require "test_helper"

# Phase 16 — les CHIFFRES de la lentille Finances, vérifiés de tête. Chaque
# test pose un décor minimal et affirme le nombre exact qu'un écran afficherait.
class FinancioQueriesTest < ActiveSupport::TestCase
  include FinancioTestHelper

  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @structure = Structure.default_for(@hub)
    @today = Date.new(2026, 9, 23)
    @bank = @hub.cash_accounts.create!(name: "Triodos", kind: "bank", iban: "BE00 1111", structure: @structure)
  end

  def scope(structure: @structure) = Financio::Scope.new(hub: @hub, structure: structure, today: @today)

  # ── ISC-1514 — la porte des pièces ─────────────────────────────────────────

  test "le réalisé exclut les dépenses prévues et les recettes en brouillon" do
    @hub.expenses.create!(name: "Réelle", amount_excl_vat_cents: 10_000, vat_rate: "0", status: "paid", invoice_date: @today)
    @hub.expenses.create!(name: "Prévue", amount_excl_vat_cents: 99_900, vat_rate: "0", status: "planned", invoice_date: @today)
    @hub.revenues.create!(name: "Encaissée", amount_excl_vat_cents: 30_000, vat_rate: "0", status: "received", date: @today)
    @hub.revenues.create!(name: "Brouillon", amount_excl_vat_cents: 88_800, vat_rate: "0", status: "draft", date: @today)
    overview = Financio::Overview.new(scope)
    assert_equal 30_000, overview.revenues_cents
    assert_equal 10_000, overview.expenses_cents
    assert_equal 20_000, overview.result_cents
  end

  # ISC-1552 — le pont avec Administratif : même pièces, marche par marche.
  test "du TTC de toutes les pièces de l'année au HT réalisé de la lentille, au centime" do
    @hub.revenues.create!(name: "Formation", amount_excl_vat_cents: 100_000, vat_rate: "21", status: "received", date: @today - 10)
    @hub.revenues.create!(name: "Devis", amount_excl_vat_cents: 40_000, vat_rate: "21", status: "draft", date: @today - 5)
    @hub.revenues.create!(name: "Facture à venir", amount_excl_vat_cents: 25_000, vat_rate: "0", status: "confirmed", date: @today + 20)
    @hub.revenues.create!(name: "L'an dernier", amount_excl_vat_cents: 999_000, vat_rate: "0", status: "received", date: @today - 1.year)
    @hub.expenses.create!(name: "Salle", amount_excl_vat_cents: 50_000, vat_rate: "6", status: "paid", invoice_date: @today - 3)
    @hub.expenses.create!(name: "Stand", amount_excl_vat_cents: 30_000, vat_rate: "21", status: "planned", invoice_date: @today + 30)

    bridge = Financio::Reconciliation.new(scope)
    rev = bridge.revenues
    assert_equal [ 121_000 + 48_400 + 25_000, 21_000 + 8_400, 40_000, 25_000, 100_000 ],
                 [ rev.admin_ttc_cents, rev.vat_cents, rev.unrealized_cents, rev.future_cents, rev.lens_cents ]
    assert rev.closes?
    exp = bridge.expenses
    assert_equal [ 53_000 + 36_300, 3_000 + 6_300, 30_000, 0, 50_000 ],
                 [ exp.admin_ttc_cents, exp.vat_cents, exp.unrealized_cents, exp.future_cents, exp.lens_cents ]
    assert exp.closes?
  end

  test "isolation : rien d'un autre hub ne remonte" do
    other = hubs(:catalunya)
    other.revenues.create!(name: "Ailleurs", amount_excl_vat_cents: 1_000_000, vat_rate: "0", status: "received", date: @today)
    assert_equal 0, Financio::Overview.new(scope).revenues_cents
    assert_equal 0, Financio::Overview.new(scope(structure: nil)).revenues_cents
  end

  test "une structure filtre, « toutes » additionne" do
    ygg = structures(:yggdrasil)
    @hub.revenues.create!(name: "Semisto", amount_excl_vat_cents: 10_000, vat_rate: "0", status: "received", date: @today, structure: @structure)
    @hub.revenues.create!(name: "Pépinière", amount_excl_vat_cents: 5_000, vat_rate: "0", status: "received", date: @today, structure: ygg)
    assert_equal 10_000, Financio::Overview.new(scope).revenues_cents
    assert_equal 5_000, Financio::Overview.new(scope(structure: ygg)).revenues_cents
    assert_equal 15_000, Financio::Overview.new(scope(structure: nil)).revenues_cents
  end

  test "une structure sans pièce ni compte est vide" do
    assert scope(structure: structures(:yggdrasil)).empty?
  end

  # ── ISC-1512 — la fraîcheur ────────────────────────────────────────────────

  test "la fraîcheur lit le compte à relevés, pas le compte en ligne qui se remplit seul" do
    stripe = @hub.cash_accounts.create!(name: "Stripe", kind: "bank", structure: @structure)
    @bank.transactions.create!(date: @today - 66, amount_cents: 1_000)
    stripe.transactions.create!(date: @today - 1, amount_cents: 1_000)
    freshness = Financio::Freshness.new(scope)
    assert_equal @today - 66, freshness.last_bank_movement_on
    assert freshness.stale?
  end

  # ── ISC-1516 / ISC-1522 — la trésorerie et sa projection ──────────────────

  test "la projection, poste par poste, au centime" do
    # Six mois pleins avant septembre : 3 000 € de sorties par mois → charges courantes 3 000 €.
    (1..6).each { |i| @bank.transactions.create!(date: Date.new(2026, 9, 1) << i, amount_cents: -300_000) }
    # Douze mois pleins d'entrées : 2 400 € au total sur 12 mois → recettes habituelles 200 €/mois… posées en un mois.
    @bank.transactions.create!(date: Date.new(2026, 3, 15), amount_cents: 240_000)
    @bank.transactions.create!(date: Date.new(2025, 1, 1), amount_cents: 5_000_000) # hors fenêtres
    @bank.transactions.create!(date: @today, amount_cents: 1_000) # ancre la fraîcheur en septembre
    # Une facture reçue non payée, due en octobre ; une dépense prévue en novembre ; une recette due en octobre.
    @hub.expenses.create!(name: "Facture", amount_excl_vat_cents: 50_000, vat_rate: "0", status: "processing",
                          invoice_date: @today, payment_date: Date.new(2026, 10, 10))
    @hub.expenses.create!(name: "Prévue", amount_excl_vat_cents: 70_000, vat_rate: "0", status: "planned", payment_date: Date.new(2026, 11, 5))
    @hub.revenues.create!(name: "À encaisser", amount_excl_vat_cents: 40_000, vat_rate: "0", status: "confirmed", date: @today)

    treasury = Financio::Treasury.new(scope)
    available = 5_000_000 + 240_000 - 1_800_000 + 1_000
    assert_equal available, treasury.available_cents
    assert_equal 300_000, treasury.monthly_outflow_cents
    assert_equal 20_000, treasury.monthly_inflow_cents

    oct, nov, dec = treasury.projection
    assert_equal Date.new(2026, 10, 1), oct.month
    assert_equal 40_000, oct.receivables_cents # due le 23/10 (délai 30 jours)
    assert_equal 50_000, oct.payables_cents
    assert_equal 0, oct.planned_cents
    assert_equal available + 40_000 + 20_000 - 50_000 - 300_000, oct.end_cents
    assert_equal 70_000, nov.planned_cents
    assert_equal oct.end_cents + 20_000 - 70_000 - 300_000, nov.end_cents
    assert_equal nov.end_cents + 20_000 - 300_000, dec.end_cents
  end

  test "trois états, selon l'autonomie face au seuil de 3 mois" do
    (1..6).each { |i| @bank.transactions.create!(date: Date.new(2026, 9, 1) << i, amount_cents: -100_000) }
    @bank.transactions.create!(date: @today, amount_cents: 600_000 + 200_000) # disponible = 2 000 €… puis on ajuste
    assert_equal :tight, Financio::Treasury.new(scope).verdict # 2 000 € / 1 000 € = 2 mois < 3

    @bank.transactions.create!(date: @today, amount_cents: 150_000) # 3,5 mois
    assert_equal :watch, Financio::Treasury.new(scope).verdict

    @bank.transactions.create!(date: @today, amount_cents: 500_000) # 8,5 mois, la projection reste au-dessus
    assert_equal :ok, Financio::Treasury.new(scope).verdict
  end

  test "le seuil de sécurité est un réglage du hub" do
    assert_equal 3.0, Financio::Settings.safety_months(@hub)
    Financio::Settings.update!(@hub, "safety_months" => "4,5")
    assert_equal 4.5, Financio::Settings.safety_months(@hub.reload)
    assert_nil Financio::Settings.reference_hourly_rate_cents(@hub)
    Financio::Settings.update!(@hub, "reference_hourly_rate_cents" => 6_500)
    assert_equal 6_500, Financio::Settings.reference_hourly_rate_cents(@hub.reload)
    Financio::Settings.update!(@hub, "reference_hourly_rate_cents" => "")
    assert_nil Financio::Settings.reference_hourly_rate_cents(@hub.reload)
  end

  # ── ISC-1525 — « pour 100 € » ──────────────────────────────────────────────

  test "pour 100 € : les parts font 100, « Non classé » compris" do
    { "Formations" => 33_300, "Design" => 33_300, "" => 33_400 }.each do |category, cents|
      @hub.revenues.create!(name: "R", amount_excl_vat_cents: cents, vat_rate: "0", status: "received", date: @today, category: category)
    end
    parts = Financio::Ledger.new(scope).hundred(:revenues)
    assert_equal 100, parts.sum(&:last)
    assert parts.any? { |line, _| line.unclassified? }
  end

  # ── ISC-1528 — prestations et heures par personne ─────────────────────────

  test "une prestation se rattache au membre par l'email du contact, jamais par le nom" do
    member = users(:two)
    contact = @hub.contacts.create!(first_name: "Deux", last_name: "Membre", email: member.email_address)
    stranger = @hub.contacts.create!(first_name: "Fournisseur", last_name: "Externe", email: "externe@example.com")
    @hub.expenses.create!(name: "Prestation", amount_excl_vat_cents: 180_000, vat_rate: "0", status: "paid", invoice_date: @today, supplier_contact: contact)
    @hub.expenses.create!(name: "Achat", amount_excl_vat_cents: 20_000, vat_rate: "0", status: "paid", invoice_date: @today, supplier_contact: stranger)
    team = Financio::Ledger.new(scope).team
    assert_equal 180_000, team.find { _1.user == member }.paid_cents
    external = team.find { _1.user.nil? }
    assert_equal 20_000, external.paid_cents
    assert_nil external.billable_hours
  end

  # ── ISC-1529 — la cascade retombe sur le résultat ─────────────────────────

  test "la cascade des pôles retombe sur le résultat, à l'euro près" do
    design = financio_pole!(@hub, "design_lab", "Design Lab")
    academy = financio_pole!(@hub, "academy", "Academy")
    @hub.revenues.create!(name: "Design", amount_excl_vat_cents: 1_000_000, vat_rate: "0", status: "received", date: @today, pole: design)
    @hub.revenues.create!(name: "Subside", amount_excl_vat_cents: 300_000, vat_rate: "0", status: "received", date: @today)
    shared = @hub.expenses.create!(name: "Partagée", amount_excl_vat_cents: 100_000, vat_rate: "0", status: "paid", invoice_date: @today)
    shared.pole_ids = [ design.id, academy.id ]
    @hub.expenses.create!(name: "Commune", amount_excl_vat_cents: 250_000, vat_rate: "0", status: "paid", invoice_date: @today)

    poles = Financio::Poles.new(scope)
    assert_equal 1_000_000 + 300_000 - 100_000 - 250_000, poles.result_cents
    assert_in_delta poles.result_cents, poles.steps_total_cents, 100
    assert_equal 950_000, poles.cards.find { _1.pole == design }.contribution_cents
    assert_equal 250_000, poles.common_expenses_cents
  end

  # ── ISC-1532 — Design Lab ──────────────────────────────────────────────────

  test "un projet sans recette rattachée n'est jamais « en perte »" do
    project = Project.create!(hub: @hub, name: "Sans lien", kind: "design", creator: @user, access: "all_access", design_phase: "implementation")
    expense = @hub.expenses.create!(name: "Plants", amount_excl_vat_cents: 50_000, vat_rate: "0", status: "paid", invoice_date: @today)
    expense.allocations.create!(project: project, amount_cents: 50_000)
    financio_timesheet!(project, user: @user, hours: 10, on: @today)
    row = Financio::DesignPortfolio.new(scope).rows.find { _1.project == project }
    assert_not row.revenues_linked?
    assert_nil row.per_hour_cents
  end

  test "le résultat par heure part du devis accepté, Semos compris" do
    project = Project.create!(hub: @hub, name: "Chapelle", kind: "design", creator: @user, access: "all_access", design_phase: "implementation")
    financio_quote!(project, creator: @user, subtotal_cents: 1_000_000)
    expense = @hub.expenses.create!(name: "Plants", amount_excl_vat_cents: 200_000, vat_rate: "0", status: "paid", invoice_date: @today)
    expense.allocations.create!(project: project, amount_cents: 200_000)
    financio_timesheet!(project, user: @user, hours: 60, on: @today)
    financio_timesheet!(project, user: @user, hours: 20, on: @today, billable: false)
    row = Financio::DesignPortfolio.new(scope).rows.find { _1.project == project }
    assert_equal 1_000_000, row.quote_cents
    assert_equal 10_000, row.per_hour_cents # (10 000 − 2 000) ÷ 80 h = 100 €/h
  end

  test "une facture partagée entre deux chantiers ne compte que pour sa part ventilée" do
    chapelle = Project.create!(hub: @hub, name: "Chapelle", kind: "design", creator: @user, access: "all_access", design_phase: "implementation")
    verger = Project.create!(hub: @hub, name: "Verger", kind: "design", creator: @user, access: "all_access", design_phase: "implementation")
    @hub.revenues.create!(name: "Facture commune", amount_excl_vat_cents: 100_000, vat_rate: "0", status: "received", date: @today,
                          allocations_attributes: [ { project_id: chapelle.id, amount_cents: 70_000 }, { project_id: verger.id, amount_cents: 30_000 } ])
    @hub.revenues.create!(name: "Brouillon", amount_excl_vat_cents: 50_000, vat_rate: "0", status: "draft", date: @today,
                          allocations_attributes: [ { project_id: verger.id, amount_cents: 50_000 } ])
    financio_timesheet!(chapelle, user: @user, hours: 1, on: @today)
    financio_timesheet!(verger, user: @user, hours: 1, on: @today)

    rows = Financio::DesignPortfolio.new(scope).rows.index_by(&:project)
    assert_equal [ 70_000, 70_000 ], [ rows[chapelle].invoiced_cents, rows[chapelle].received_cents ]
    assert_equal 30_000, rows[verger].invoiced_cents # le brouillon n'entre pas
    report = Financio::ProjectReport.new(verger)
    assert_equal [ 30_000, 30_000, 1 ], [ report.invoiced_cents, report.received_cents, report.revenues.count ]
  end

  # ── ISC-1537 → ISC-1541 — les kilomètres ──────────────────────────────────

  test "les km : total, coût au tarif du hub, voitures multiples sans nom" do
    project = Project.create!(hub: @hub, name: "Chantier", kind: "design", creator: @user, access: "all_access")
    financio_timesheet!(project, user: users(:one), hours: 6, on: @today, km: 80)
    financio_timesheet!(project, user: users(:two), hours: 6, on: @today, km: 60)
    financio_timesheet!(project, user: users(:two), hours: 2, on: @today - 1, km: 0)
    mileage = Financio::Mileage.new(scope)
    assert_equal 140, mileage.total_km
    assert_equal 2, mileage.trips
    assert_equal 140 * @hub.mileage_rate_cents, mileage.cost_cents
    day = mileage.shared_days.first
    assert_equal 2, day.cars
    assert_equal 60, day.avoidable_km # tout sauf le plus long trajet
    assert_not day.respond_to?(:users)
  end

  # ── ISC-1513 — la couverture, en montant ──────────────────────────────────

  test "la part sans pôle se mesure en montant, et reste inconnue sans pièce" do
    assert_nil Financio::Coverage.new(scope, scope.year_to_date).revenues_without_pole_ratio
    design = financio_pole!(@hub, "design_lab", "Design Lab")
    @hub.revenues.create!(name: "Avec", amount_excl_vat_cents: 25_000, vat_rate: "0", status: "received", date: @today, pole: design)
    @hub.revenues.create!(name: "Sans", amount_excl_vat_cents: 75_000, vat_rate: "0", status: "received", date: @today)
    assert_in_delta 0.75, Financio::Coverage.new(scope, scope.year_to_date).revenues_without_pole_ratio, 0.0001
  end

  # ── ISC-1518 — la courbe finit sur le solde du jour ────────────────────────

  test "le dernier point réel de la courbe est le solde du jour" do
    @bank.transactions.create!(date: @today - 200, amount_cents: 500_000)
    @bank.transactions.create!(date: @today - 3, amount_cents: -120_000)
    treasury = Financio::Treasury.new(scope)
    assert_equal 12, treasury.history.size
    assert_equal treasury.available_cents, treasury.history.last.balance_cents
    assert_equal 15, treasury.series.size
  end

  # ── ISC-1533 / ISC-1542 — devis en attente, signaux ───────────────────────

  test "un devis envoyé attend une réponse, et devient un signal" do
    project = Project.create!(hub: @hub, name: "Namur", kind: "design", creator: @user, access: "all_access", design_phase: "offer")
    financio_quote!(project, creator: @user, subtotal_cents: 1_480_000, status: "sent")
    assert_equal 1, Financio::DesignPortfolio.new(scope).pending_quotes.size
    signal = Financio::Signals.new(scope).pending_quotes
    assert_equal 1_480_000, signal.params[:amount_cents]
  end

  test "les signaux sont absents quand rien ne les justifie" do
    signals = Financio::Signals.new(scope)
    assert_nil signals.late_receivables
    assert_nil signals.pending_quotes
    assert_nil signals.below_threshold
  end

  test "la projection sous le seuil devient un signal" do
    (1..6).each { |i| @bank.transactions.create!(date: Date.new(2026, 9, 1) << i, amount_cents: -100_000) }
    @bank.transactions.create!(date: @today, amount_cents: 600_000 + 350_000) # 3,5 mois, puis la projection s'érode
    signal = Financio::Signals.new(scope).below_threshold
    assert signal, "la projection passe sous 3 mois : le signal devait apparaître"
    assert_operator signal.params[:projected_cents], :<, signal.params[:threshold_cents]
  end

  # ── ISC-1547 / ISC-1548 — coûts unitaires ─────────────────────────────────

  test "une formation, ses recettes et dépenses ; un m² de design, avec ou sans taux de référence" do
    training = Project.create!(hub: @hub, name: "Cursus", kind: "academy", creator: @user, access: "all_access")
    @hub.revenues.create!(name: "Inscriptions", amount_excl_vat_cents: 300_000, vat_rate: "0", status: "received", date: @today, project: training)
    salle = @hub.expenses.create!(name: "Salle", amount_excl_vat_cents: 100_000, vat_rate: "0", status: "paid", invoice_date: @today)
    salle.allocations.create!(project: training, amount_cents: 100_000)
    row = Financio::UnitCosts.new(scope).trainings.find { _1.project == training }
    assert_equal 300_000, row.revenues_cents
    assert_equal 100_000, row.expenses_cents

    garden = Project.create!(hub: @hub, name: "Jardin", kind: "design", creator: @user, access: "all_access", design_area_m2: 400)
    plants = @hub.expenses.create!(name: "Plants", amount_excl_vat_cents: 200_000, vat_rate: "0", status: "paid", invoice_date: @today)
    plants.allocations.create!(project: garden, amount_cents: 200_000)
    financio_timesheet!(garden, user: @user, hours: 10, on: @today)
    design = Financio::UnitCosts.new(scope).designs.find { _1.project == garden }
    assert_equal 500, design.per_m2_cents # 2 000 € ÷ 400 m², heures non valorisées
    Financio::Settings.update!(@hub, "reference_hourly_rate_cents" => 6_000)
    design = Financio::UnitCosts.new(scope).designs.find { _1.project == garden }
    assert_equal 650, design.per_m2_cents # (2 000 € + 10 h × 60 €) ÷ 400 m²
  end

  # ── ISC-1549 — le projet de budget ────────────────────────────────────────

  test "le projet de budget prend les douze derniers mois tant que l'année n'est pas finie" do
    unit = Financio::UnitCosts.new(scope)
    assert_equal 2027, unit.budget_year
    assert_not unit.reference_complete?
    assert_equal (@today << 12) + 1, unit.reference_range.first
  end
end
