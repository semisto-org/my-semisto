# v2 : l'ACCUEIL d'Administratif en React (`/app/administration`), tel que
# l'écran v1 `Administratio::OverviewController#show` le compose : les
# indicateurs de la période (recettes, dépenses, résultat, caisse) avec leur
# écart à l'an passé et leur courbe mensuelle, l'argent en suspens
# (`OutstandingPayments`), ce qui demande un geste et les échéances
# (`AdministratioAccueil`), les pièces récentes ; et, pour la coquille de la
# lentille, la barre (groupes, entrées et badges de `AdministratioBarreHelper`),
# les structures et les exercices. Mêmes services que la v1, donc mêmes
# chiffres. Lecture pure : rien n'est créé (la v1 crée la caisse absente, ici
# elle vaut zéro).
#
# Les liens mènent aux écrans v1 tant que leur écran v2 n'existe pas, avec le
# filtre de structure et l'exercice (que la v1 retient en session, comme ici).
class Administratio::AccueilVue
  EXPENSE_DATE = Administratio::OverviewController::EXPENSE_DATE
  REVENUE_DATE = Administratio::OverviewController::REVENUE_DATE
  ACCUEIL_V2 = "/app/administration".freeze
  TONS = { urgent: "urgent", a_faire: "a_faire", association: "association" }.freeze

  attr_reader :hub, :user, :structure, :annee, :admin

  # `annee` : l'exercice choisi (nil = tous les exercices) ; `periode_cle` : le
  # trimestre en cours (« 2026-T4 ») quand on le demande, comme `period` en v1.
  def initialize(hub:, user:, structure:, annee:, periode_cle: nil, today: Date.current)
    @hub, @user, @structure, @annee, @today = hub, user, structure, annee, today
    @admin = hub.memberships.exists?(user_id: user.id, role: "admin")
    poser_periode(periode_cle)
  end

  def as_json(*)
    {
      contexte: contexte,
      barre: barre,
      periode: periode_json,
      indicateurs: indicateurs,
      vide: !donnees?,
      en_suspens: donnees? ? en_suspens : nil,
      a_traiter: donnees? ? a_traiter : nil,
      echeances: donnees? ? echeances : [],
      recentes: donnees? ? recentes : nil
    }
  end

  # La coquille seule (barre, structures, exercices), pour les autres écrans.
  def cadre = { contexte: contexte, barre: barre }

  # Un écran de la lentille (v2 s'il est refait, v1 sinon), avec la structure
  # regardée et l'exercice : pour les liens que composent les autres vues.
  def lien(path, **args) = v1(path, **args)

  # La plage de l'exercice choisi (nil : tous), la même règle que
  # `Administratio::Exercice#exercice_periode` : l'exercice propre de la
  # structure regardée quand il commence cette année-là, sinon l'année civile.
  def exercice_periode
    return nil unless annee
    @exercice_periode ||= begin
      own = structure && hub.fiscal_years.where(structure_id: structure.id)
                               .where("EXTRACT(YEAR FROM starts_on) = ?", annee).first
      own ? own.range : Date.new(annee).all_year
    end
  end

  # Les années proposées, de la première activité à l'année en cours (comme
  # `exercice_annees`), avec leur statut (clôturée quand TOUS ses exercices le sont).
  def exercices
    first = [
      hub.fiscal_years.minimum(:starts_on),
      hub.expenses.minimum(Arel.sql("COALESCE(invoice_date, created_at::date)")),
      hub.revenues.minimum(Arel.sql("COALESCE(date, created_at::date)")),
      hub.transactions.minimum(:date)
    ].compact.map(&:year)
    finish = [ @today.year, hub.fiscal_years.maximum(:starts_on)&.year, annee ].compact.max
    start = [ first.min || finish, annee || finish ].min
    statuses = statuts_exercices
    (start..finish).to_a.reverse.map { |a| { annee: a, cloture: statuses[a] == "closed" } }
  end

  private

  attr_reader :today

  def poser_periode(key)
    @range = exercice_periode || today.all_year
    @year = annee || today.year
    @trimestre_courant = VatReturn::Quarter.of(today)
    @trimestre_courant = nil unless @range.cover?(today)
    @trimestre = @trimestre_courant if @trimestre_courant && VatReturn::Quarter.from_key(key) == @trimestre_courant
    @range = @trimestre.range if @trimestre
  end

  def statuts_exercices
    scope = hub.fiscal_years
    scope = scope.where(structure_id: structure.id) if structure
    scope.pluck(Arel.sql("EXTRACT(YEAR FROM starts_on)::int"), :status)
         .group_by(&:first)
         .transform_values { |l| l.all? { |_, s| s == "closed" } ? "closed" : "open" }
  end

  # ── Contexte et barre ────────────────────────────────────────────────────

  def contexte
    {
      structures: hub.structures.ordered.map { |s| { id: s.id, nom: s.name } },
      structure: structure && { id: structure.id, nom: structure.name },
      exercice: annee,
      exercices: exercices,
      admin: admin
    }
  end

  def barre
    groups = [
      [ :argent, [ [ :transactions, :administratio_transactions_path ],
                   [ :reconciliation, :administratio_reconciliation_path, :rapprocher ],
                   [ :caisse, :administratio_caisse_path ] ] ],
      [ :pieces, [ [ :expenses, :administratio_expenses_path, :a_payer ],
                   [ :revenues, :administratio_revenues_path ],
                   [ :sales_invoices, :administratio_sales_invoices_path ],
                   [ :suppliers, :administratio_fournisseurs_path ],
                   [ :peppol_invoices, :administratio_peppol_invoices_path, :peppol_a_traiter ],
                   [ :mileage_claims, :administratio_mileage_claims_path, :km_a_valider ] ] ],
      [ :comptoir, [ [ :products, :administratio_products_path ], [ :sales, :administratio_sales_path ] ] ],
      [ :association, [ [ :members, :administratio_members_path ],
                        [ :general_assemblies, :administratio_general_assemblies_path ],
                        [ :governance, :administratio_governance_path ],
                        [ :volunteers, :administratio_volunteers_path ] ] ],
      [ :rapports, [ [ :deadlines, :administratio_deadlines_path ],
                     [ :tva, :administratio_tva_path ],
                     [ :fiscal_years, :administratio_fiscal_years_path ],
                     [ :budgets, :administratio_budget_path ],
                     [ :subsidies, :administratio_subsidies_path ] ] ]
    ]
    counters = compteurs_barre
    {
      accueil: { cle: "overview", libelle: t("barre.entrees.overview"),
                 url: structure ? "#{ACCUEIL_V2}?structure_id=#{structure.id}" : ACCUEIL_V2 },
      groupes: groups.map do |key, entries|
        { cle: key.to_s, libelle: t("barre.groupes.#{key}"),
          entrees: entries.map do |entry, path, badge|
            n = badge && counters[badge].to_i
            { cle: entry.to_s, libelle: t("barre.entrees.#{entry}"), url: v1(path), badge: n&.positive? ? n : nil }
          end }
      end,
      reglages: [ { cle: "structures", libelle: t("barre.entrees.structures"), url: v1(:administratio_structures_path) },
                  { cle: "finance_categories", libelle: t("barre.entrees.finance_categories"), url: v1(:administratio_finance_categories_path) },
                  { cle: "journal", libelle: t("barre.entrees.journal"), url: v1(:journal_v2) } ]
    }
  end

  # Les badges de la barre, comme `administratio_compteurs` (bornés à l'exercice,
  # la boîte Peppol étant une file sans exercice).
  def compteurs_barre
    period = exercice_periode
    km = MileageClaim.visible_to(user, hub).where(status: "submitted")
    km = km.where(created_at: period.first.beginning_of_day..period.last.end_of_day) if period
    queries = {
      rapprocher: period ? hub.transactions.to_reconcile.where(date: period) : hub.transactions.to_reconcile,
      a_payer: hub.expenses.where(status: "ready_for_payment").for_period(period),
      km_a_valider: km,
      peppol_a_traiter: hub.billit_invoices.cost.pending
    }
    queries.transform_values { |rel| rel.unscope(:order).count }
  end

  def periode_json
    {
      libelle: @trimestre ? @trimestre.label : t("accueil.periode.exercice", year: @year),
      annee: @year,
      trimestre: @trimestre_courant && { cle: @trimestre_courant.key, libelle: t("accueil.periode.trimestre") },
      actif: @trimestre ? "trimestre" : "exercice"
    }
  end

  # ── Indicateurs ──────────────────────────────────────────────────────────

  def expenses = @expenses ||= par_structure(hub.expenses)
  def revenues = @revenues ||= par_structure(hub.revenues)
  def par_structure(scope) = structure ? scope.where(structure_id: structure.id) : scope

  def caisse
    return @caisse if defined?(@caisse)
    target = structure || Structure.default_for(hub)
    @caisse = hub.cash_accounts.caisses.find_by(structure_id: target&.id)
  end

  def donnees?
    return @donnees if defined?(@donnees)
    @donnees = expenses.exists? || revenues.exists? || (caisse.present? && caisse.transactions.exists?)
  end

  # `date_sql` est l'une des deux constantes de la v1 (jamais une saisie).
  def dans(scope, date_sql, range) = scope.where(Arel.sql(date_sql).between(range.first..range.last))
  def somme(scope, date_sql, range) = dans(scope, date_sql, range).sum(:total_incl_vat_cents)

  def indicateurs
    home = service
    revenues_list = somme(revenues, REVENUE_DATE, @range)
    expenses_list = somme(expenses, EXPENSE_DATE, @range)
    a_date = [ @range.last, today ].min
    before = (@range.first.prev_year)..(a_date.prev_year)
    up_to = @range.first..a_date
    r_series = home.serie_mensuelle(revenues, REVENUE_DATE, @range)
    d_series = home.serie_mensuelle(expenses, EXPENSE_DATE, @range)
    to = @range.last < today ? @range.last : nil
    {
      annee_comparee: @year - 1,
      recettes: { cents: revenues_list, ecart: ecart(somme(revenues, REVENUE_DATE, up_to), somme(revenues, REVENUE_DATE, before)), serie: r_series },
      depenses: { cents: expenses_list, ecart: ecart(somme(expenses, EXPENSE_DATE, up_to), somme(expenses, EXPENSE_DATE, before)), serie: d_series },
      resultat: { cents: revenues_list - expenses_list,
                  pot_commun_cents: dans(revenues, REVENUE_DATE, @range).contributions_cents.to_i,
                  serie: r_series.zip(d_series).map { |r, d| r - d } },
      caisse: {
        cents: caisse ? (to ? caisse.transactions.where(date: ..to).sum(:amount_cents) : caisse.balance_cents) : 0,
        au: to&.iso8601,
        serie: caisse ? home.solde_mensuel(caisse, @range) : [],
        url: v1(:administratio_caisse_path)
      }
    }
  end

  # Écart relatif en pour cent, arrondi ; nil sans base de comparaison.
  def ecart(now, before)
    return nil unless before.positive?
    ((now - before) * 100.0 / before).round
  end

  def service
    @service ||= AdministratioAccueil.new(hub: hub, user: user, structure: structure, periode: exercice_periode)
  end

  # ── L'argent en suspens ──────────────────────────────────────────────────

  def en_suspens
    pending = OutstandingPayments.new(hub: hub, structure: structure, today: today)
    {
      a_payer: bloc_suspens(pending.payables, :payables, v1(:administratio_expenses_path, status: "ready_for_payment")),
      a_encaisser: bloc_suspens(pending.receivables, :receivables, v1(:administratio_revenues_path, status: "confirmed"))
    }
  end

  def bloc_suspens(summary, key, url_list)
    {
      titre: t("accueil.outstanding.#{key}.title"),
      vide: t("accueil.outstanding.#{key}.empty"),
      total_cents: summary.total_cents,
      nombre: summary.count,
      en_traitement: summary.status_counts["processing"].to_i,
      en_retard: summary.overdue_count,
      en_retard_cents: summary.overdue_cents,
      url: url_list,
      autres: summary.more,
      pieces: summary.shown.map do |item|
        {
          id: item.id,
          libelle: item.party || item.label || t("accueil.outstanding.#{key}.unnamed"),
          detail: item.party ? item.label : nil,
          en_traitement: item.status == "processing",
          echeance: item.due_on.iso8601,
          jours_de_retard: item.overdue?(today) ? item.days_late(today) : nil,
          montant_cents: item.amount_cents,
          url: item.kind == :expense ? depense_v2(item.id) : recette_v2(item.id)
        }
      end
    }
  end

  # ── À traiter et échéances ───────────────────────────────────────────────

  def a_traiter
    rows = service.a_traiter
    {
      total: service.a_traiter_total,
      lignes: rows.map do |l|
        route, args = l.path_params
        {
          cle: l.key.to_s,
          libelle: t("accueil.a_traiter.lignes.#{l.key}"),
          indice: l.hint && t("accueil.a_traiter.hints.#{l.hint.first}", **l.hint.last),
          ton: TONS.fetch(l.ton),
          nombre: l.count,
          montant_cents: l.amount_cents.to_i.positive? ? l.amount_cents.to_i : nil,
          url: url_ligne(route, args)
        }
      end
    }
  end

  def echeances
    service.echeances(today: today).map do |e|
      route, args = e.chemin
      {
        cle: e.key.to_s,
        date: e.date.iso8601,
        titre: e.key == :tva ? t("accueil.echeances.tva", quarter: e.titre) : (e.titre || t("accueil.echeances.ag")),
        detail: e.detail.presence,
        jours: (e.date - today).to_i,
        url: url_ligne(route, args)
      }
    end
  end

  # ── Pièces récentes ──────────────────────────────────────────────────────

  def recentes
    {
      recettes: {
        url: v1(:administratio_revenues_path),
        pieces: revenues.for_period(exercice_periode).recent.limit(5).map do |r|
          piece(r, r.date, r.category, recette_v2(r.id))
        end
      },
      depenses: {
        url: v1(:administratio_expenses_path),
        pieces: expenses.for_period(exercice_periode).recent.limit(5).map do |d|
          piece(d, d.invoice_date, d.supplier, depense_v2(d.id))
        end
      }
    }
  end

  def piece(p, date, detail, url)
    { id: p.id, libelle: p.name.presence, date: date&.iso8601, detail: detail.presence, montant_cents: p.total_incl_vat_cents.to_i, url: url }
  end

  # ── Outils ───────────────────────────────────────────────────────────────

  CHEMINS = Rails.application.routes.url_helpers

  # Un écran v1, avec la structure regardée et l'exercice choisi (la v1 le
  # retient en session : on y arrive sur le même exercice qu'ici).
  # Les écrans déjà refaits en React prennent la place de leur écran v1, avec
  # les mêmes paramètres.
  V2 = { administratio_expenses_path: "/app/administration/expenses", administratio_revenues_path: "/app/administration/revenues",
         administratio_fournisseurs_path: "/app/administration/suppliers", administratio_mileage_claims_path: "/app/administration/mileage",
         administratio_tva_path: "/app/administration/vat", administratio_caisse_path: "/app/administration/cash",
         administratio_transactions_path: "/app/administration/transactions",
         administratio_reconciliation_path: "/app/administration/reconciliation",
         administratio_peppol_invoices_path: "/app/administration/peppol",
         administratio_sales_invoices_path: "/app/administration/invoices",
         administratio_invoice_emails_path: "/app/administration/invoice-templates",
         administratio_products_path: "/app/administration/products", administratio_sales_path: "/app/administration/sales",
         administratio_fiscal_years_path: "/app/administration/fiscal-years",
         administratio_members_path: "/app/administration/members",
         administratio_deadlines_path: "/app/administration/deadlines",
         administratio_volunteers_path: "/app/administration/volunteers",
         administratio_subsidies_path: "/app/administration/subsidies",
         administratio_budget_path: "/app/administration/budget",
         listing_administratio_tva_path: "/app/administration/vat/listing",
         administratio_general_assemblies_path: "/app/administration/assemblies",
         administratio_governance_path: "/app/administration/governance",
         administratio_structures_path: "/app/administration/structures",
         administratio_finance_categories_path: "/app/administration/categories",
         administratio_coda_imports_path: "/app/administration/coda",
         # Le journal des pièces n'a pas d'écran v1 : il naît en v2 (A24).
         journal_v2: "/app/administration/journal" }.freeze

  def v1(path, **args)
    year = annee || Administratio::Exercice::TOUS
    scope = structure ? { structure_id: structure.id } : {}
    return "#{V2[path]}?#{{ fiscal_year: year, **scope, **args }.to_query}" if V2.key?(path)
    CHEMINS.public_send(path, { exercice: year, **scope, **args })
  end

  # L'adresse d'une ligne « à traiter » ou d'une échéance. Un exercice précis
  # s'ouvre dans le tiroir de la liste des exercices, pas sur sa page v1.
  def url_ligne(route, args)
    return v1(:administratio_fiscal_years_path, record: args[:id]) if route == :fiscal_year
    v1(:"administratio_#{route}_path", **args)
  end

  # Une dépense s'ouvre dans le tiroir de la liste v2.
  def depense_v2(id) = v1(:administratio_expenses_path, record: id)
  # Une recette aussi.
  def recette_v2(id) = v1(:administratio_revenues_path, record: id)

  def t(key, **args) = I18n.t("administratio.#{key}", **args)
end
