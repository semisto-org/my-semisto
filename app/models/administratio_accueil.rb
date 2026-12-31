# Administratif façon Stripe, PR 2 (2026-10-20) — L'ACCUEIL D'ADMINISTRATIF : ce
# qui demande un geste (« À traiter »), les échéances qu'on peut DÉDUIRE des
# données, et les séries mensuelles des indicateurs. Lecture pure.
#
# Chaque montant respecte la structure choisie : un chiffre d'une autre
# structure sur l'accueil d'Yggdrasil serait un mensonge. Les écrans d'arrivée
# reçoivent le même filtre par leurs paramètres (`status`, `fee_status`…).
class AdministratioAccueil
  Ligne    = Data.define(:key, :ton, :count, :amount_cents, :path_params, :hint)
  Echeance = Data.define(:key, :date, :titre, :detail, :chemin)

  attr_reader :hub, :user, :structure, :periode

  # `periode` (2026-10-22) : l'exercice choisi dans la barre. Les pièces, les
  # mouvements et les frais km « À traiter » s'y bornent ; l'association
  # (cotisations, effectifs) et les exercices à clôturer n'ont pas d'exercice.
  def initialize(hub:, user:, structure: nil, periode: nil)
    @hub, @user, @structure, @periode = hub, user, structure, periode
  end

  # Les lignes, dans l'ordre du geste : la compta d'abord, l'association ensuite.
  # Une ligne vide ne s'affiche pas. Les dépenses à payer et les recettes à
  # encaisser ont quitté cette liste le 2026-11-01 : elles ont leurs deux blocs
  # en tête de l'accueil (`OutstandingPayments`).
  def a_traiter
    @a_traiter ||= [
      mouvements,
      sans_justificatif(:depenses, expenses),
      sans_justificatif(:recettes, revenues),
      frais_km("submitted", :a_faire),
      (frais_km("approved", :a_faire) if admin?),
      exercices_a_cloturer,
      cotisations(:overdue, :urgent),
      cotisations(:pending, :association),
      devenir_effectif
    ].compact.select { |l| l.count.positive? }
  end

  def a_traiter_total = a_traiter.sum(&:count)

  # Échéances déduites des données : la prochaine déclaration TVA de chaque
  # structure assujettie, la prochaine assemblée générale.
  def echeances(today: Date.current)
    @echeances ||= begin
      vat = structures_assujetties.map do |st|
        q, due = prochaine_tva(today, structure: st)
        Echeance.new(:tva, due, q.label, st.name, [ :tva, { quarter: q.key, structure_id: st.id } ])
      end
      ag = GeneralAssembly.next_for(hub, on: today, structure: structure)
      list = vat
      list += [ Echeance.new(:ag, ag.held_on, ag.title.presence, ag.structure&.name, [ :general_assemblies, {} ]) ] if ag
      list.sort_by(&:date)
    end
  end

  # Belgique, déclaration trimestrielle : le 25 du mois qui suit le trimestre
  # (`Quarter#due_on`). On montre la prochaine qui n'est ni passée ni déjà
  # déposée pour la structure (priorité 5 : le dépôt est inscrit).
  def prochaine_tva(today = Date.current, structure: nil)
    q = VatReturn::Quarter.of(today.beginning_of_quarter - 1)
    return [ q, q.due_on ] if q.due_on >= today && !(structure && declaree?(structure, q))
    q = VatReturn::Quarter.of(today)
    [ q, q.due_on ]
  end

  # Sommes TTC par mois sur `range` jusqu'au mois en cours (mois sans pièce = 0),
  # pour les courbes.
  def serie_mensuelle(scope, date_sql, range)
    month = mois_de(range).select { |m| m <= Date.current }
    sums = scope.where("#{date_sql} BETWEEN ? AND ?", range.first, range.last)
                  .group(Arel.sql("date_trunc('month', #{date_sql})"))
                  .sum(:total_incl_vat_cents)
                  .transform_keys { |k| k.to_date.beginning_of_month }
    month.map { |m| sums[m].to_i }
  end

  # Solde de la caisse à la fin de chaque mois de `range` (mois futurs exclus).
  def solde_mensuel(cash_register, range)
    month = mois_de(range).select { |m| m <= Date.current }
    return [] if month.empty?
    before = cash_register.transactions.where(date: ...month.first).sum(:amount_cents)
    by_month = cash_register.transactions.where(date: month.first..month.last.end_of_month)
                     .group(Arel.sql("date_trunc('month', date)")).sum(:amount_cents)
                     .transform_keys { |k| k.to_date.beginning_of_month }
    running_total = before
    month.map { |m| running_total += by_month[m].to_i }
  end

  def mois_de(range)
    m = range.first.beginning_of_month
    out = []
    while m <= range.last
      out << m
      m = m.next_month
    end
    out
  end

  private

  def declaree?(structure, quarter) = structure.vat_declarations.exists?(year: quarter.year, quarter: quarter.number)

  def admin? = hub.memberships.exists?(user_id: user.id, role: "admin")

  def par_structure(scope) = structure ? scope.where(structure_id: structure.id) : scope

  def expenses = par_structure(hub.expenses).for_period(periode)
  def revenues = par_structure(hub.revenues).for_period(periode)

  def mouvements
    scope = hub.transactions.to_reconcile
    scope = scope.where(date: periode) if periode
    scope = scope.joins(:cash_account).where(cash_accounts: { structure_id: structure.id }) if structure
    Ligne.new(:mouvements, :a_faire, scope.count, scope.sum("ABS(transactions.amount_cents)"),
              [ :reconciliation, {} ], nil)
  end

  # 2026-10-21 — les pièces entrées dans les comptes qui attendent encore leur
  # justificatif : le point de départ de la compta du trimestre.
  def sans_justificatif(key, scope)
    scope = scope.sans_justificatif
    Ligne.new(:"#{key}_sans_justificatif", :a_faire, scope.count, scope.sum(:total_incl_vat_cents),
              [ (key == :depenses ? :expenses : :revenues), { justificatif: "manquant" } ], nil)
  end

  def frais_km(status, tone)
    scope = par_structure(MileageClaim.visible_to(user, hub)).where(status: status)
    scope = scope.where(created_at: periode.first.beginning_of_day..periode.last.end_of_day) if periode
    Ligne.new(:"frais_km_#{status}", tone, scope.count, scope.sum(:amount_cents),
              [ :mileage_claims, { status: status } ], nil)
  end

  # Audit comptable (#1583) — les exercices terminés mais encore ouverts. La
  # ligne mène au plus ancien : c'est par lui que la clôture commence.
  def exercices_a_cloturer
    list = par_structure(FiscalYear.a_cloturer(hub)).includes(:structure).to_a
    return Ligne.new(:exercices_a_cloturer, :a_faire, 0, nil, nil, nil) if list.empty?
    older = list.first
    hint = [ :exercice_a_cloturer, { count: list.size, exercice: older.label, structure: older.structure.name } ]
    Ligne.new(:exercices_a_cloturer, :a_faire, list.size, nil, [ :fiscal_year, { id: older.id } ], hint)
  end

  # Même compte que les pastilles de la liste des membres
  # (`MemberEnrollment.fee_status_counts`).
  def cotisations(status, tone)
    @inscriptions ||= par_structure(hub.member_enrollments).includes(:membership_fees).to_a
    @comptes_cotisations ||= MemberEnrollment.fee_status_counts(@inscriptions)
    chosen = @inscriptions.select { |e| e.fee_status == status }
    amount = status == :pending ? chosen.sum { |e| e.membership_fees.select { |f| f.status == "pending" }.sum(&:amount_cents) } : nil
    Ligne.new(:"cotisations_#{status}", tone, @comptes_cotisations[status.to_s].to_i, amount,
              [ :members, { fee_status: status.to_s } ], nil)
  end

  def devenir_effectif
    scope = hub.effectif_requests.pending
    scope = scope.joins(:member_enrollment).where(member_enrollments: { structure_id: structure.id }) if structure
    n = scope.count
    ag = GeneralAssembly.next_for(hub, structure: structure) if n.positive?
    hint = ag ? [ :devenir_effectif_ag, { date: I18n.l(ag.held_on, format: :long) } ] : nil
    Ligne.new(:devenir_effectif, :association, n, nil, [ :members, {} ], hint)
  end

  def structures_assujetties
    list = structure ? [ structure ] : hub.structures.ordered.to_a
    list.reject(&:franchise?)
  end
end
