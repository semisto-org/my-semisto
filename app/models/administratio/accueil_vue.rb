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
  def lien(chemin, **args) = v1(chemin, **args)

  # La plage de l'exercice choisi (nil : tous), la même règle que
  # `Administratio::Exercice#exercice_periode` : l'exercice propre de la
  # structure regardée quand il commence cette année-là, sinon l'année civile.
  def exercice_periode
    return nil unless annee
    @exercice_periode ||= begin
      propre = structure && hub.fiscal_years.where(structure_id: structure.id)
                               .where("EXTRACT(YEAR FROM starts_on) = ?", annee).first
      propre ? propre.range : Date.new(annee).all_year
    end
  end

  # Les années proposées, de la première activité à l'année en cours (comme
  # `exercice_annees`), avec leur statut (clôturée quand TOUS ses exercices le sont).
  def exercices
    premieres = [
      hub.fiscal_years.minimum(:starts_on),
      hub.expenses.minimum(Arel.sql("COALESCE(invoice_date, created_at::date)")),
      hub.revenues.minimum(Arel.sql("COALESCE(date, created_at::date)")),
      hub.transactions.minimum(:date)
    ].compact.map(&:year)
    fin = [ @today.year, hub.fiscal_years.maximum(:starts_on)&.year, annee ].compact.max
    debut = [ premieres.min || fin, annee || fin ].min
    statuts = statuts_exercices
    (debut..fin).to_a.reverse.map { |a| { annee: a, cloture: statuts[a] == "closed" } }
  end

  private

  attr_reader :today

  def poser_periode(cle)
    @range = exercice_periode || today.all_year
    @year = annee || today.year
    @trimestre_courant = VatReturn::Quarter.of(today)
    @trimestre_courant = nil unless @range.cover?(today)
    @trimestre = @trimestre_courant if @trimestre_courant && VatReturn::Quarter.from_key(cle) == @trimestre_courant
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
    groupes = [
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
    compteurs = compteurs_barre
    {
      accueil: { cle: "overview", libelle: t("barre.entrees.overview"),
                 url: structure ? "#{ACCUEIL_V2}?structure_id=#{structure.id}" : ACCUEIL_V2 },
      groupes: groupes.map do |cle, entrees|
        { cle: cle.to_s, libelle: t("barre.groupes.#{cle}"),
          entrees: entrees.map do |entree, chemin, badge|
            n = badge && compteurs[badge].to_i
            { cle: entree.to_s, libelle: t("barre.entrees.#{entree}"), url: v1(chemin), badge: n&.positive? ? n : nil }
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
    periode = exercice_periode
    km = MileageClaim.visible_to(user, hub).where(status: "submitted")
    km = km.where(created_at: periode.first.beginning_of_day..periode.last.end_of_day) if periode
    requetes = {
      rapprocher: periode ? hub.transactions.to_reconcile.where(date: periode) : hub.transactions.to_reconcile,
      a_payer: hub.expenses.where(status: "ready_for_payment").for_period(periode),
      km_a_valider: km,
      peppol_a_traiter: hub.billit_invoices.cost.pending
    }
    requetes.transform_values { |rel| rel.unscope(:order).count }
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
    cible = structure || Structure.default_for(hub)
    @caisse = hub.cash_accounts.caisses.find_by(structure_id: cible&.id)
  end

  def donnees?
    return @donnees if defined?(@donnees)
    @donnees = expenses.exists? || revenues.exists? || (caisse.present? && caisse.transactions.exists?)
  end

  # `date_sql` est l'une des deux constantes de la v1 (jamais une saisie).
  def dans(scope, date_sql, plage) = scope.where(Arel.sql(date_sql).between(plage.first..plage.last))
  def somme(scope, date_sql, plage) = dans(scope, date_sql, plage).sum(:total_incl_vat_cents)

  def indicateurs
    accueil = service
    recettes = somme(revenues, REVENUE_DATE, @range)
    depenses = somme(expenses, EXPENSE_DATE, @range)
    a_date = [ @range.last, today ].min
    avant = (@range.first.prev_year)..(a_date.prev_year)
    jusque = @range.first..a_date
    serie_r = accueil.serie_mensuelle(revenues, REVENUE_DATE, @range)
    serie_d = accueil.serie_mensuelle(expenses, EXPENSE_DATE, @range)
    au = @range.last < today ? @range.last : nil
    {
      annee_comparee: @year - 1,
      recettes: { cents: recettes, ecart: ecart(somme(revenues, REVENUE_DATE, jusque), somme(revenues, REVENUE_DATE, avant)), serie: serie_r },
      depenses: { cents: depenses, ecart: ecart(somme(expenses, EXPENSE_DATE, jusque), somme(expenses, EXPENSE_DATE, avant)), serie: serie_d },
      resultat: { cents: recettes - depenses,
                  pot_commun_cents: dans(revenues, REVENUE_DATE, @range).contributions_cents.to_i,
                  serie: serie_r.zip(serie_d).map { |r, d| r - d } },
      caisse: {
        cents: caisse ? (au ? caisse.transactions.where(date: ..au).sum(:amount_cents) : caisse.balance_cents) : 0,
        au: au&.iso8601,
        serie: caisse ? accueil.solde_mensuel(caisse, @range) : [],
        url: v1(:administratio_caisse_path)
      }
    }
  end

  # Écart relatif en pour cent, arrondi ; nil sans base de comparaison.
  def ecart(maintenant, avant)
    return nil unless avant.positive?
    ((maintenant - avant) * 100.0 / avant).round
  end

  def service
    @service ||= AdministratioAccueil.new(hub: hub, user: user, structure: structure, periode: exercice_periode)
  end

  # ── L'argent en suspens ──────────────────────────────────────────────────

  def en_suspens
    suspens = OutstandingPayments.new(hub: hub, structure: structure, today: today)
    {
      a_payer: bloc_suspens(suspens.payables, :payables, v1(:administratio_expenses_path, status: "ready_for_payment")),
      a_encaisser: bloc_suspens(suspens.receivables, :receivables, v1(:administratio_revenues_path, status: "confirmed"))
    }
  end

  def bloc_suspens(resume, cle, url_liste)
    {
      titre: t("accueil.outstanding.#{cle}.title"),
      vide: t("accueil.outstanding.#{cle}.empty"),
      total_cents: resume.total_cents,
      nombre: resume.count,
      en_traitement: resume.status_counts["processing"].to_i,
      en_retard: resume.overdue_count,
      en_retard_cents: resume.overdue_cents,
      url: url_liste,
      autres: resume.more,
      pieces: resume.shown.map do |item|
        {
          id: item.id,
          libelle: item.party || item.label || t("accueil.outstanding.#{cle}.unnamed"),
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
    lignes = service.a_traiter
    {
      total: service.a_traiter_total,
      lignes: lignes.map do |l|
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

  def v1(chemin, **args)
    base = { exercice: annee || Administratio::Exercice::TOUS }
    base[:structure_id] = structure.id if structure
    if V2.key?(chemin)
      args = args.merge(annee: args.delete(:year)) if chemin == :listing_administratio_tva_path && args.key?(:year)
      return "#{V2[chemin]}?#{base.merge(args).to_query}"
    end
    CHEMINS.public_send(chemin, base.merge(args))
  end

  # L'adresse d'une ligne « à traiter » ou d'une échéance. Un exercice précis
  # s'ouvre dans le tiroir de la liste des exercices, pas sur sa page v1.
  def url_ligne(route, args)
    return v1(:administratio_fiscal_years_path, fiche: args[:id]) if route == :fiscal_year
    v1(:"administratio_#{route}_path", **args)
  end

  # Une dépense s'ouvre dans le tiroir de la liste v2.
  def depense_v2(id) = v1(:administratio_expenses_path, piece: id)
  # Une recette aussi.
  def recette_v2(id) = v1(:administratio_revenues_path, piece: id)

  def t(cle, **args) = I18n.t("administratio.#{cle}", **args)
end
