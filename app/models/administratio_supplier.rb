# 2026-10-21 (Michael) — la PAGE D'UN FOURNISSEUR d'Administratif : toutes les
# pièces d'une même contrepartie, dépenses ET recettes, et ce qu'on en tire.
#
# « Fournisseur » au sens large : la contrepartie d'une pièce, organisation ou
# personne, client compris. Deux portes d'entrée, parce que la donnée est double :
#   • un CONTACT (`expenses.supplier_contact_id`, `revenues.contact_id`) ;
#   • un NOM tapé à la main (`expenses.supplier`) — la majorité des dépenses
#     n'ont que lui (mesuré en prod le 2026-10-21 : 53 sur 63).
# Les deux se rejoignent : la page d'un contact prend aussi les dépenses dont le
# fournisseur tapé porte son nom, et un nom qui désigne un seul contact du hub
# ouvre la page de ce contact (`pour_nom`). La comparaison ignore la casse et
# les espaces de bord, jamais davantage : « Google » et « Google Ireland » restent
# deux fournisseurs, on ne devine pas.
#
# Tout se lit dans le hub (`hub.expenses`, `hub.revenues`) : aucune fuite.
class AdministratioSupplier
  # Statuts qui ne sont pas encore soldés.
  EXPENSES_TO_PAY   = %w[planned processing ready_for_payment].freeze
  REVENUES_TO_COLLECT = %w[draft confirmed].freeze

  YearView = Struct.new(:year, :expenses_excl_vat, :expenses_vat, :expenses_incl_vat, :expenses_count,
                     :revenues_excl_vat, :revenues_vat, :revenues_incl_vat, :revenues_count, keyword_init: true)
  Part = Struct.new(:label, :cents, :nb, :color, keyword_init: true)

  attr_reader :hub, :contact, :structure, :year

  # Le contact qu'un nom tapé désigne sans ambiguïté, sinon nil.
  def self.contact_named(hub, name)
    n = normalize(name)
    id = n && contacts_by_name(hub, [ n ])[n]
    id && hub.contacts.find_by(id: id)
  end

  def self.normalize(name) = name.to_s.squish.downcase.presence

  # ── Le répertoire : une ligne par fournisseur, pour la liste ──────────────
  # 2026-11-01 (Michael) — la liste montre les montants HTVA (`*_ht`), se trie
  # par colonne, se filtre par rôle, et dit pour chaque contact s'il est membre
  # cotisant de l'ASBL et ce que porte son portefeuille Semos. Les montants TTC
  # restent calculés : « À payer » est ce qui sortira de la banque, donc TTC.
  ROLES = %w[supplier client both].freeze
  # Colonnes triables : clé d'URL => valeur de tri d'une ligne. Le sens par défaut
  # d'une colonne de montant ou de date est décroissant (le plus lourd, le plus
  # récent d'abord) : c'est ce qu'on cherche en cliquant.
  SORTS = {
    "expenses" => ->(l) { l.expenses_excl_vat },
    "revenues" => ->(l) { l.revenues_excl_vat },
    "to_pay"   => ->(l) { l.to_pay },
    "latest"   => ->(l) { l.latest }
  }.freeze
  # The column each sort reads (its label, and the header of the v1 table).
  SORTED_COLUMNS = { "expenses" => "depenses", "revenues" => "recettes", "to_pay" => "a_payer", "latest" => "derniere" }.freeze

  Row = Struct.new(:contact, :name, :expenses_incl_vat, :expenses_excl_vat, :expenses_count, :revenues_incl_vat, :revenues_excl_vat, :revenues_count,
                     :to_pay, :latest, :member, :membership_fee_until, :semos_cents, keyword_init: true) do
    def total = expenses_excl_vat + revenues_excl_vat
    def nb = expenses_count + revenues_count

    def role
      if expenses_count.positive? && revenues_count.positive? then "both"
      elsif revenues_count.positive? then "client"
      else "supplier"
      end
    end

    # Membre cotisant : une adhésion à l'ASBL dont la cotisation (payée ou
    # offerte, comme partout ailleurs : `MemberEnrollment#in_good_standing?`)
    # court encore aujourd'hui. « echue » = membre connu, cotisation passée.
    def membership_fee
      return nil unless membership_fee_until || member
      membership_fee_until && membership_fee_until >= Date.current ? "en_ordre" : "echue"
    end
  end

  # Regroupe en mémoire (quelques milliers de pièces au plus par hub) : un nom
  # tapé qui désigne un seul contact rejoint la ligne de ce contact, comme sur
  # la page. Les pièces sans contrepartie n'entrent pas au répertoire.
  def self.directory(hub, structure: nil, period: nil, q: nil, roles: nil, sort_order: nil, direction: nil)
    dep = hub.expenses.for_period(period)
    rec = hub.revenues.where.not(contact_id: nil).for_period(period)
    if structure
      dep = dep.where(structure_id: structure.id)
      rec = rec.where(structure_id: structure.id)
    end
    date_d = Arel.sql("COALESCE(expenses.invoice_date, expenses.created_at::date)")
    date_r = Arel.sql("COALESCE(revenues.date, revenues.created_at::date)")
    d_rows = dep.pluck(:supplier_contact_id, :supplier, :total_incl_vat_cents, :amount_excl_vat_cents, :status, date_d)
    r_rows = rec.pluck(:contact_id, :total_incl_vat_cents, :amount_excl_vat_cents, date_r)

    names = d_rows.filter_map { |cid, s, *| normalize(s) if cid.nil? }.uniq
    by_name = contacts_by_name(hub, names)
    rows = {}
    row = lambda do |key, name|
      rows[key] ||= Row.new(name: name, expenses_incl_vat: 0, expenses_excl_vat: 0, expenses_count: 0,
                                revenues_incl_vat: 0, revenues_excl_vat: 0, revenues_count: 0, to_pay: 0)
    end

    d_rows.each do |cid, s, ttc, ht, status, date|
      n = normalize(s)
      cid ||= by_name[n]
      next if cid.nil? && n.nil?
      l = row.call(cid ? [ :c, cid ] : [ :n, n ], s.to_s.squish)
      l.expenses_incl_vat += ttc.to_i
      l.expenses_excl_vat += ht.to_i
      l.expenses_count += 1
      l.to_pay += ttc.to_i if EXPENSES_TO_PAY.include?(status)
      l.latest = [ l.latest, date ].compact.max
    end
    r_rows.each do |cid, ttc, ht, date|
      l = row.call([ :c, cid ], nil)
      l.revenues_incl_vat += ttc.to_i
      l.revenues_excl_vat += ht.to_i
      l.revenues_count += 1
      l.latest = [ l.latest, date ].compact.max
    end

    contacts = hub.contacts.where(id: rows.keys.filter_map { |t, id| id if t == :c }).index_by(&:id)
    rows.each { |(t, id), l| next unless t == :c; l.contact = contacts[id]; l.name = l.contact&.civil_name.presence || l.name }
    result = rows.values.select { |l| l.name.present? }
    if (searched = normalize(q))
      result = result.select { |l| l.name.downcase.include?(searched) }
    end
    roles = Array(roles).map(&:to_s) & ROLES
    result = result.select { |l| roles.include?(l.role) } if roles.any?
    enrich_members(hub, result, structure: structure)
    sort_rows(result, sort_order, direction)
  end

  # Le tri d'une colonne ; sans tri demandé, le plus lourd (HTVA) en tête. Une
  # ligne sans date (impossible en pratique) finit toujours en bas. Le nom
  # départage, pour un ordre stable d'une page à l'autre.
  def self.sort_rows(rows, sort, direction)
    key = SORTS[sort.to_s]
    return rows.sort_by { |l| [ -l.total, l.name.downcase ] } unless key
    with, without = rows.partition { |l| key.call(l) }
    sorted = with.sort_by { |l| [ key.call(l), l.name.downcase ] }
    sorted = sorted.reverse unless direction.to_s == "asc"
    sorted + without.sort_by { |l| l.name.downcase }
  end

  # Le membre derrière chaque contact du répertoire (lien CRM `member_id`, à
  # défaut l'adresse e-mail, principale ou secondaire confirmée, comme l'écran
  # Membres), sa cotisation à l'ASBL et son portefeuille Semos. En LECTURE
  # seule, et en quatre requêtes pour toute la liste. Le portefeuille n'est lu
  # que s'il est domicilié dans ce hub : rien d'un autre hub ne s'affiche ici.
  def self.enrich_members(hub, rows, structure: nil)
    with_contact = rows.select(&:contact)
    return if with_contact.empty?

    emails = with_contact.filter_map { |l| l.contact.email.to_s.strip.downcase.presence if l.contact.member_id.nil? }.uniq
    by_email = {}
    if emails.any?
      Member.where(email: emails).pluck(:email, :id).each { |e, id| by_email[e] ||= id }
      MemberEmail.confirmed.where(email: emails).pluck(:email, :member_id).each { |e, id| by_email[e] ||= id }
    end
    member_of = with_contact.to_h { |l| [ l, l.contact.member_id || by_email[l.contact.email.to_s.strip.downcase] ] }
    ids = member_of.values.compact.uniq
    return if ids.empty?

    memberships = hub.member_enrollments.where(member_id: ids)
                   .where("member_enrollments.left_on IS NULL OR member_enrollments.left_on > ?", Date.current)
    memberships = memberships.where(structure_id: structure.id) if structure
    members = memberships.distinct.pluck(:member_id).to_set
    up_to = MembershipFee.paid.where(member_enrollment_id: memberships.select(:id))
                           .joins(:member_enrollment).group("member_enrollments.member_id").maximum(:ends_on)

    wallets = hub.semos_accounts.open.wallets.where(member_id: ids).pluck(:member_id, :id).to_h
    balances = Hash.new(0)
    if wallets.any?
      SemosEntry.where(credit_account_id: wallets.values).group(:credit_account_id).sum(:amount_cents).each { |id, c| balances[id] += c }
      SemosEntry.where(debit_account_id: wallets.values).group(:debit_account_id).sum(:amount_cents).each { |id, c| balances[id] -= c }
    end

    member_of.each do |l, mid|
      next unless mid
      l.member = members.include?(mid)
      l.membership_fee_until = up_to[mid]
      l.semos_cents = balances[wallets[mid]] if wallets[mid]
    end
  end

  # { nom normalisé => id du contact } pour les noms qui désignent UN contact.
  def self.contacts_by_name(hub, names)
    return {} if names.empty?
    expr = "LOWER(BTRIM(CONCAT_WS(' ', NULLIF(BTRIM(contacts.first_name), ''), NULLIF(BTRIM(contacts.last_name), ''))))"
    rows = hub.contacts.where("LOWER(BTRIM(contacts.organisation_name)) IN (:n) OR #{expr} IN (:n)", n: names)
              .pluck(:id, Arel.sql("LOWER(BTRIM(contacts.organisation_name))"), Arel.sql(expr))
    candidates = Hash.new { |h, k| h[k] = [] }
    rows.each { |id, org, person| [ org, person ].compact.uniq.each { |n| candidates[n] << id if names.include?(n) } }
    candidates.select { |_, ids| ids.uniq.one? }.transform_values(&:first)
  end

  # `period` : la plage exacte de l'exercice choisi quand elle n'est pas
  # l'année civile `year` (l'exercice propre d'une structure, écran v2).
  def initialize(hub, contact: nil, name: nil, structure: nil, year: nil, period: nil)
    raise ArgumentError, "contact ou nom" if contact.nil? && name.blank?
    @hub, @contact, @structure, @year = hub, contact, structure, year
    @period = period
    @name = name.to_s.squish.presence
  end

  def name = contact&.civil_name.presence || @name

  # Les noms tapés qui désignent ce fournisseur.
  def names
    [ @name, contact&.civil_name, contact&.organisation_name ].filter_map { |n| self.class.normalize(n) }.uniq
  end

  # ── Les pièces, sur TOUTE la vie du fournisseur (structure comprise) ──────
  def all_expenses
    @all_expenses ||= begin
      rel = hub.expenses
      rel = rel.where(structure_id: structure.id) if structure
      by_name = names.any? ? Expense.sanitize_sql([ "LOWER(BTRIM(expenses.supplier)) IN (?)", names ]) : "FALSE"
      if contact
        rel.where("expenses.supplier_contact_id = :id OR #{by_name}", id: contact.id)
      else
        rel.where(by_name)
      end
    end
  end

  def all_revenues
    @all_revenues ||= begin
      rel = contact ? hub.revenues.where(contact_id: contact.id) : hub.revenues.none
      structure ? rel.where(structure_id: structure.id) : rel
    end
  end

  # ── …et sur la période choisie (une année civile, ou tout) ──────────────
  def period = @period || (year && (Date.new(year, 1, 1)..Date.new(year, 12, 31)))
  def expenses = all_expenses.for_period(period)
  def revenues = all_revenues.for_period(period)

  # Les années où le fournisseur a au moins une pièce, la plus récente d'abord.
  def years
    @years ||= (
      all_expenses.pluck(Arel.sql("DISTINCT EXTRACT(YEAR FROM COALESCE(expenses.invoice_date, expenses.created_at::date))::int")) +
      all_revenues.pluck(Arel.sql("DISTINCT EXTRACT(YEAR FROM COALESCE(revenues.date, revenues.created_at::date))::int"))
    ).compact.uniq.sort.reverse
  end

  def supplier? = all_expenses.exists?
  def client? = all_revenues.exists?
  def empty? = !supplier? && !client?

  # ── Indicateurs de la période ─────────────────────────────────────────────
  def expenses_incl_vat = @expenses_incl_vat ||= expenses.sum(:total_incl_vat_cents)
  def expenses_excl_vat  = @expenses_excl_vat ||= expenses.sum(:amount_excl_vat_cents)
  def expenses_count  = @expenses_count ||= expenses.count
  def revenues_incl_vat = @revenues_incl_vat ||= revenues.sum(:total_incl_vat_cents)
  def revenues_excl_vat  = @revenues_excl_vat ||= revenues.sum(:amount_excl_vat_cents)
  def revenues_count  = @revenues_count ||= revenues.count

  # Ce qui reste dû, toutes périodes confondues : une facture de l'an passé
  # encore à payer compte AUJOURD'HUI.
  def to_pay = all_expenses.where(status: EXPENSES_TO_PAY)
  def to_pay_cents = @to_pay_cents ||= to_pay.sum(:total_incl_vat_cents)
  def to_collect = all_revenues.where(status: REVENUES_TO_COLLECT)
  def to_collect_cents = @to_collect_cents ||= to_collect.sum(:total_incl_vat_cents)

  def without_receipt_count
    @without_receipt_count ||= all_expenses.without_receipt.count + all_revenues.without_receipt.count
  end

  def first_record
    @first_record ||= [
      all_expenses.minimum(Arel.sql("COALESCE(expenses.invoice_date, expenses.created_at::date)")),
      all_revenues.minimum(Arel.sql("COALESCE(revenues.date, revenues.created_at::date)"))
    ].compact.min
  end

  def last_record
    @last_record ||= [
      all_expenses.maximum(Arel.sql("COALESCE(expenses.invoice_date, expenses.created_at::date)")),
      all_revenues.maximum(Arel.sql("COALESCE(revenues.date, revenues.created_at::date)"))
    ].compact.max
  end

  # ── Par année (ou par trimestre quand une année est choisie) ──────────────
  # Un tableau de lignes, la plus récente d'abord ; la clé est l'année (Integer)
  # ou le trimestre (« T1 »…).
  def by_period
    @by_period ||= begin
      d_key = year ? "EXTRACT(QUARTER FROM COALESCE(expenses.invoice_date, expenses.created_at::date))::int" :
                      "EXTRACT(YEAR FROM COALESCE(expenses.invoice_date, expenses.created_at::date))::int"
      r_key = year ? "EXTRACT(QUARTER FROM COALESCE(revenues.date, revenues.created_at::date))::int" :
                      "EXTRACT(YEAR FROM COALESCE(revenues.date, revenues.created_at::date))::int"
      d = expenses.group(Arel.sql(d_key)).pluck(Arel.sql("#{d_key}, SUM(amount_excl_vat_cents), SUM(vat_cents), SUM(total_incl_vat_cents), COUNT(*)"))
                  .to_h { |k, *v| [ k, v ] }
      r = revenues.group(Arel.sql(r_key)).pluck(Arel.sql("#{r_key}, SUM(amount_excl_vat_cents), SUM(vat_cents), SUM(total_incl_vat_cents), COUNT(*)"))
                  .to_h { |k, *v| [ k, v ] }
      (d.keys | r.keys).compact.sort.reverse.map do |k|
        dh, dt, dc, dn = d[k] || [ 0, 0, 0, 0 ]
        rh, rt, rc, rn = r[k] || [ 0, 0, 0, 0 ]
        YearView.new(year: (year ? "T#{k}" : k), expenses_excl_vat: dh.to_i, expenses_vat: dt.to_i, expenses_incl_vat: dc.to_i, expenses_count: dn.to_i,
                  revenues_excl_vat: rh.to_i, revenues_vat: rt.to_i, revenues_incl_vat: rc.to_i, revenues_count: rn.to_i)
      end
    end
  end

  # ── Répartition de la période ─────────────────────────────────────────────
  # Par pôle, en HTVA. Une dépense posée sur plusieurs pôles s'y partage à parts
  # égales (la liste la montre segmentée de la même façon) ; une pièce sans pôle
  # forme sa propre part, pour qu'elle se voie.
  def by_pole
    @by_pole ||= begin
      parts = Hash.new { |h, k| h[k] = [ 0, 0 ] }
      expenses.includes(:poles).each do |ex|
        poles = ex.poles.to_a.presence || [ nil ]
        poles.each { |p| parts[p][0] += ex.amount_excl_vat_cents / poles.size; parts[p][1] += 1 }
      end
      revenues.includes(:pole).each { |rev| parts[rev.pole][0] += rev.amount_excl_vat_cents; parts[rev.pole][1] += 1 }
      parts.map { |pole, (cents, nb)| [ pole, cents, nb ] }.sort_by { |_, cents, _| -cents }
    end
  end

  # Par catégorie, en HTVA, les plus lourdes d'abord.
  def by_category
    @by_category ||= begin
      d = expenses.group(:category).pluck(:category, Arel.sql("SUM(amount_excl_vat_cents)"), Arel.sql("COUNT(*)"))
      r = revenues.group(:category).pluck(:category, Arel.sql("SUM(amount_excl_vat_cents)"), Arel.sql("COUNT(*)"))
      (d + r).group_by { |c, _, _| c.to_s }.map { |c, rows| [ c, rows.sum { _2.to_i }, rows.sum { _3.to_i } ] }
             .sort_by { |_, cents, _| -cents }
    end
  end

  # ── Mouvements bancaires ──────────────────────────────────────────────────
  # Ceux qui soldent ses pièces de la période…
  def reconciled_transactions
    @reconciled_transactions ||= Transaction
      .where(reconciled_document_type: "Expense", reconciled_document_id: expenses.select(:id))
      .or(Transaction.where(reconciled_document_type: "Revenue", reconciled_document_id: revenues.select(:id)))
      .includes(:cash_account).order(date: :desc, id: :desc).to_a
  end

  # …et ceux qui portent son nom mais attendent encore leur pièce : c'est là
  # que la page aide le rapprochement. La banque écrit la contrepartie à sa
  # façon (« NOTION LABS, INC. ») : un nom d'au moins 5 lettres se cherche donc
  # DANS le libellé ; plus court, il doit l'égaler (« SNCB » ne doit pas
  # attraper tout ce qui contient ces lettres).
  def transactions_to_reconcile
    return [] if names.empty?
    @transactions_to_reconcile ||= begin
      conditions = names.map do |n|
        if n.length >= 5
          Transaction.sanitize_sql([ "transactions.counterpart ILIKE ?", "%#{Transaction.sanitize_sql_like(n)}%" ])
        else
          Transaction.sanitize_sql([ "LOWER(BTRIM(transactions.counterpart)) = ?", n ])
        end
      end
      rel = hub.transactions.to_reconcile.where(conditions.join(" OR "))
      rel = rel.where(cash_accounts: { structure_id: structure.id }) if structure
      rel.includes(:cash_account).order(date: :desc, id: :desc).limit(50).to_a
    end
  end
end
