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
class AdministratioFournisseur
  # Statuts qui ne sont pas encore soldés.
  DEPENSES_A_PAYER   = %w[planned processing ready_for_payment].freeze
  RECETTES_A_ENCAISSER = %w[draft confirmed].freeze

  Annee = Struct.new(:annee, :depenses_ht, :depenses_tva, :depenses_ttc, :depenses_nb,
                     :recettes_ht, :recettes_tva, :recettes_ttc, :recettes_nb, keyword_init: true)
  Part = Struct.new(:libelle, :cents, :nb, :couleur, keyword_init: true)

  attr_reader :hub, :contact, :structure, :annee

  # Le contact qu'un nom tapé désigne sans ambiguïté, sinon nil.
  def self.contact_au_nom(hub, nom)
    n = normaliser(nom)
    id = n && contacts_par_nom(hub, [ n ])[n]
    id && hub.contacts.find_by(id: id)
  end

  def self.normaliser(nom) = nom.to_s.squish.downcase.presence

  # ── Le répertoire : une ligne par fournisseur, pour la liste ──────────────
  # 2026-11-01 (Michael) — la liste montre les montants HTVA (`*_ht`), se trie
  # par colonne, se filtre par rôle, et dit pour chaque contact s'il est membre
  # cotisant de l'ASBL et ce que porte son portefeuille Semos. Les montants TTC
  # restent calculés : « À payer » est ce qui sortira de la banque, donc TTC.
  ROLES = %w[supplier client both].freeze
  # Colonnes triables : clé d'URL => valeur de tri d'une ligne. Le sens par défaut
  # d'une colonne de montant ou de date est décroissant (le plus lourd, le plus
  # récent d'abord) : c'est ce qu'on cherche en cliquant.
  TRIS = {
    "expenses" => ->(l) { l.depenses_ht },
    "revenues" => ->(l) { l.recettes_ht },
    "to_pay"   => ->(l) { l.a_payer },
    "latest"   => ->(l) { l.derniere }
  }.freeze
  # The column each sort reads (its label, and the header of the v1 table).
  SORTED_COLUMNS = { "expenses" => "depenses", "revenues" => "recettes", "to_pay" => "a_payer", "latest" => "derniere" }.freeze

  Ligne = Struct.new(:contact, :nom, :depenses_ttc, :depenses_ht, :depenses_nb, :recettes_ttc, :recettes_ht, :recettes_nb,
                     :a_payer, :derniere, :membre, :cotisation_jusquau, :semos_cents, keyword_init: true) do
    def total = depenses_ht + recettes_ht
    def nb = depenses_nb + recettes_nb

    def role
      if depenses_nb.positive? && recettes_nb.positive? then "both"
      elsif recettes_nb.positive? then "client"
      else "supplier"
      end
    end

    # Membre cotisant : une adhésion à l'ASBL dont la cotisation (payée ou
    # offerte, comme partout ailleurs : `MemberEnrollment#in_good_standing?`)
    # court encore aujourd'hui. « echue » = membre connu, cotisation passée.
    def cotisation
      return nil unless cotisation_jusquau || membre
      cotisation_jusquau && cotisation_jusquau >= Date.current ? "en_ordre" : "echue"
    end
  end

  # Regroupe en mémoire (quelques milliers de pièces au plus par hub) : un nom
  # tapé qui désigne un seul contact rejoint la ligne de ce contact, comme sur
  # la page. Les pièces sans contrepartie n'entrent pas au répertoire.
  def self.repertoire(hub, structure: nil, periode: nil, q: nil, roles: nil, tri: nil, sens: nil)
    dep = hub.expenses.for_period(periode)
    rec = hub.revenues.where.not(contact_id: nil).for_period(periode)
    if structure
      dep = dep.where(structure_id: structure.id)
      rec = rec.where(structure_id: structure.id)
    end
    date_d = Arel.sql("COALESCE(expenses.invoice_date, expenses.created_at::date)")
    date_r = Arel.sql("COALESCE(revenues.date, revenues.created_at::date)")
    d_rows = dep.pluck(:supplier_contact_id, :supplier, :total_incl_vat_cents, :amount_excl_vat_cents, :status, date_d)
    r_rows = rec.pluck(:contact_id, :total_incl_vat_cents, :amount_excl_vat_cents, date_r)

    noms = d_rows.filter_map { |cid, s, *| normaliser(s) if cid.nil? }.uniq
    par_nom = contacts_par_nom(hub, noms)
    lignes = {}
    ligne = lambda do |cle, nom|
      lignes[cle] ||= Ligne.new(nom: nom, depenses_ttc: 0, depenses_ht: 0, depenses_nb: 0,
                                recettes_ttc: 0, recettes_ht: 0, recettes_nb: 0, a_payer: 0)
    end

    d_rows.each do |cid, s, ttc, ht, status, date|
      n = normaliser(s)
      cid ||= par_nom[n]
      next if cid.nil? && n.nil?
      l = ligne.call(cid ? [ :c, cid ] : [ :n, n ], s.to_s.squish)
      l.depenses_ttc += ttc.to_i
      l.depenses_ht += ht.to_i
      l.depenses_nb += 1
      l.a_payer += ttc.to_i if DEPENSES_A_PAYER.include?(status)
      l.derniere = [ l.derniere, date ].compact.max
    end
    r_rows.each do |cid, ttc, ht, date|
      l = ligne.call([ :c, cid ], nil)
      l.recettes_ttc += ttc.to_i
      l.recettes_ht += ht.to_i
      l.recettes_nb += 1
      l.derniere = [ l.derniere, date ].compact.max
    end

    contacts = hub.contacts.where(id: lignes.keys.filter_map { |t, id| id if t == :c }).index_by(&:id)
    lignes.each { |(t, id), l| next unless t == :c; l.contact = contacts[id]; l.nom = l.contact&.nom_civil.presence || l.nom }
    resultat = lignes.values.select { |l| l.nom.present? }
    if (cherche = normaliser(q))
      resultat = resultat.select { |l| l.nom.downcase.include?(cherche) }
    end
    roles = Array(roles).map(&:to_s) & ROLES
    resultat = resultat.select { |l| roles.include?(l.role) } if roles.any?
    enrichir_membres(hub, resultat, structure: structure)
    trier(resultat, tri, sens)
  end

  # Le tri d'une colonne ; sans tri demandé, le plus lourd (HTVA) en tête. Une
  # ligne sans date (impossible en pratique) finit toujours en bas. Le nom
  # départage, pour un ordre stable d'une page à l'autre.
  def self.trier(lignes, tri, sens)
    cle = TRIS[tri.to_s]
    return lignes.sort_by { |l| [ -l.total, l.nom.downcase ] } unless cle
    avec, sans = lignes.partition { |l| cle.call(l) }
    tries = avec.sort_by { |l| [ cle.call(l), l.nom.downcase ] }
    tries = tries.reverse unless sens.to_s == "asc"
    tries + sans.sort_by { |l| l.nom.downcase }
  end

  # Le membre derrière chaque contact du répertoire (lien CRM `member_id`, à
  # défaut l'adresse e-mail, principale ou secondaire confirmée, comme l'écran
  # Membres), sa cotisation à l'ASBL et son portefeuille Semos. En LECTURE
  # seule, et en quatre requêtes pour toute la liste. Le portefeuille n'est lu
  # que s'il est domicilié dans ce hub : rien d'un autre hub ne s'affiche ici.
  def self.enrichir_membres(hub, lignes, structure: nil)
    avec_contact = lignes.select(&:contact)
    return if avec_contact.empty?

    emails = avec_contact.filter_map { |l| l.contact.email.to_s.strip.downcase.presence if l.contact.member_id.nil? }.uniq
    par_email = {}
    if emails.any?
      Member.where(email: emails).pluck(:email, :id).each { |e, id| par_email[e] ||= id }
      MemberEmail.confirmed.where(email: emails).pluck(:email, :member_id).each { |e, id| par_email[e] ||= id }
    end
    membre_de = avec_contact.to_h { |l| [ l, l.contact.member_id || par_email[l.contact.email.to_s.strip.downcase] ] }
    ids = membre_de.values.compact.uniq
    return if ids.empty?

    adhesions = hub.member_enrollments.where(member_id: ids)
                   .where("member_enrollments.left_on IS NULL OR member_enrollments.left_on > ?", Date.current)
    adhesions = adhesions.where(structure_id: structure.id) if structure
    adherents = adhesions.distinct.pluck(:member_id).to_set
    jusquau = MembershipFee.paid.where(member_enrollment_id: adhesions.select(:id))
                           .joins(:member_enrollment).group("member_enrollments.member_id").maximum(:ends_on)

    portefeuilles = hub.semos_accounts.open.wallets.where(member_id: ids).pluck(:member_id, :id).to_h
    soldes = Hash.new(0)
    if portefeuilles.any?
      SemosEntry.where(credit_account_id: portefeuilles.values).group(:credit_account_id).sum(:amount_cents).each { |id, c| soldes[id] += c }
      SemosEntry.where(debit_account_id: portefeuilles.values).group(:debit_account_id).sum(:amount_cents).each { |id, c| soldes[id] -= c }
    end

    membre_de.each do |l, mid|
      next unless mid
      l.membre = adherents.include?(mid)
      l.cotisation_jusquau = jusquau[mid]
      l.semos_cents = soldes[portefeuilles[mid]] if portefeuilles[mid]
    end
  end

  # { nom normalisé => id du contact } pour les noms qui désignent UN contact.
  def self.contacts_par_nom(hub, noms)
    return {} if noms.empty?
    expr = "LOWER(BTRIM(CONCAT_WS(' ', NULLIF(BTRIM(contacts.first_name), ''), NULLIF(BTRIM(contacts.last_name), ''))))"
    rows = hub.contacts.where("LOWER(BTRIM(contacts.organisation_name)) IN (:n) OR #{expr} IN (:n)", n: noms)
              .pluck(:id, Arel.sql("LOWER(BTRIM(contacts.organisation_name))"), Arel.sql(expr))
    candidats = Hash.new { |h, k| h[k] = [] }
    rows.each { |id, org, personne| [ org, personne ].compact.uniq.each { |n| candidats[n] << id if noms.include?(n) } }
    candidats.select { |_, ids| ids.uniq.one? }.transform_values(&:first)
  end

  # `periode` : la plage exacte de l'exercice choisi quand elle n'est pas
  # l'année civile `annee` (l'exercice propre d'une structure, écran v2).
  def initialize(hub, contact: nil, nom: nil, structure: nil, annee: nil, periode: nil)
    raise ArgumentError, "contact ou nom" if contact.nil? && nom.blank?
    @hub, @contact, @structure, @annee = hub, contact, structure, annee
    @periode = periode
    @nom = nom.to_s.squish.presence
  end

  def nom = contact&.nom_civil.presence || @nom

  # Les noms tapés qui désignent ce fournisseur.
  def noms
    [ @nom, contact&.nom_civil, contact&.organisation_name ].filter_map { |n| self.class.normaliser(n) }.uniq
  end

  # ── Les pièces, sur TOUTE la vie du fournisseur (structure comprise) ──────
  def toutes_depenses
    @toutes_depenses ||= begin
      rel = hub.expenses
      rel = rel.where(structure_id: structure.id) if structure
      par_nom = noms.any? ? Expense.sanitize_sql([ "LOWER(BTRIM(expenses.supplier)) IN (?)", noms ]) : "FALSE"
      if contact
        rel.where("expenses.supplier_contact_id = :id OR #{par_nom}", id: contact.id)
      else
        rel.where(par_nom)
      end
    end
  end

  def toutes_recettes
    @toutes_recettes ||= begin
      rel = contact ? hub.revenues.where(contact_id: contact.id) : hub.revenues.none
      structure ? rel.where(structure_id: structure.id) : rel
    end
  end

  # ── …et sur la période choisie (une année civile, ou tout) ──────────────
  def periode = @periode || (annee && (Date.new(annee, 1, 1)..Date.new(annee, 12, 31)))
  def depenses = toutes_depenses.for_period(periode)
  def recettes = toutes_recettes.for_period(periode)

  # Les années où le fournisseur a au moins une pièce, la plus récente d'abord.
  def annees
    @annees ||= (
      toutes_depenses.pluck(Arel.sql("DISTINCT EXTRACT(YEAR FROM COALESCE(expenses.invoice_date, expenses.created_at::date))::int")) +
      toutes_recettes.pluck(Arel.sql("DISTINCT EXTRACT(YEAR FROM COALESCE(revenues.date, revenues.created_at::date))::int"))
    ).compact.uniq.sort.reverse
  end

  def fournisseur? = toutes_depenses.exists?
  def client? = toutes_recettes.exists?
  def vide? = !fournisseur? && !client?

  # ── Indicateurs de la période ─────────────────────────────────────────────
  def depenses_ttc = @depenses_ttc ||= depenses.sum(:total_incl_vat_cents)
  def depenses_ht  = @depenses_ht ||= depenses.sum(:amount_excl_vat_cents)
  def depenses_nb  = @depenses_nb ||= depenses.count
  def recettes_ttc = @recettes_ttc ||= recettes.sum(:total_incl_vat_cents)
  def recettes_ht  = @recettes_ht ||= recettes.sum(:amount_excl_vat_cents)
  def recettes_nb  = @recettes_nb ||= recettes.count

  # Ce qui reste dû, toutes périodes confondues : une facture de l'an passé
  # encore à payer compte AUJOURD'HUI.
  def a_payer = toutes_depenses.where(status: DEPENSES_A_PAYER)
  def a_payer_cents = @a_payer_cents ||= a_payer.sum(:total_incl_vat_cents)
  def a_encaisser = toutes_recettes.where(status: RECETTES_A_ENCAISSER)
  def a_encaisser_cents = @a_encaisser_cents ||= a_encaisser.sum(:total_incl_vat_cents)

  def sans_justificatif_nb
    @sans_justificatif_nb ||= toutes_depenses.sans_justificatif.count + toutes_recettes.sans_justificatif.count
  end

  def premiere_piece
    @premiere_piece ||= [
      toutes_depenses.minimum(Arel.sql("COALESCE(expenses.invoice_date, expenses.created_at::date)")),
      toutes_recettes.minimum(Arel.sql("COALESCE(revenues.date, revenues.created_at::date)"))
    ].compact.min
  end

  def derniere_piece
    @derniere_piece ||= [
      toutes_depenses.maximum(Arel.sql("COALESCE(expenses.invoice_date, expenses.created_at::date)")),
      toutes_recettes.maximum(Arel.sql("COALESCE(revenues.date, revenues.created_at::date)"))
    ].compact.max
  end

  # ── Par année (ou par trimestre quand une année est choisie) ──────────────
  # Un tableau de lignes, la plus récente d'abord ; la clé est l'année (Integer)
  # ou le trimestre (« T1 »…).
  def par_periode
    @par_periode ||= begin
      cle_d = annee ? "EXTRACT(QUARTER FROM COALESCE(expenses.invoice_date, expenses.created_at::date))::int" :
                      "EXTRACT(YEAR FROM COALESCE(expenses.invoice_date, expenses.created_at::date))::int"
      cle_r = annee ? "EXTRACT(QUARTER FROM COALESCE(revenues.date, revenues.created_at::date))::int" :
                      "EXTRACT(YEAR FROM COALESCE(revenues.date, revenues.created_at::date))::int"
      d = depenses.group(Arel.sql(cle_d)).pluck(Arel.sql("#{cle_d}, SUM(amount_excl_vat_cents), SUM(vat_cents), SUM(total_incl_vat_cents), COUNT(*)"))
                  .to_h { |k, *v| [ k, v ] }
      r = recettes.group(Arel.sql(cle_r)).pluck(Arel.sql("#{cle_r}, SUM(amount_excl_vat_cents), SUM(vat_cents), SUM(total_incl_vat_cents), COUNT(*)"))
                  .to_h { |k, *v| [ k, v ] }
      (d.keys | r.keys).compact.sort.reverse.map do |k|
        dh, dt, dc, dn = d[k] || [ 0, 0, 0, 0 ]
        rh, rt, rc, rn = r[k] || [ 0, 0, 0, 0 ]
        Annee.new(annee: (annee ? "T#{k}" : k), depenses_ht: dh.to_i, depenses_tva: dt.to_i, depenses_ttc: dc.to_i, depenses_nb: dn.to_i,
                  recettes_ht: rh.to_i, recettes_tva: rt.to_i, recettes_ttc: rc.to_i, recettes_nb: rn.to_i)
      end
    end
  end

  # ── Répartition de la période ─────────────────────────────────────────────
  # Par pôle, en HTVA. Une dépense posée sur plusieurs pôles s'y partage à parts
  # égales (la liste la montre segmentée de la même façon) ; une pièce sans pôle
  # forme sa propre part, pour qu'elle se voie.
  def par_pole
    @par_pole ||= begin
      parts = Hash.new { |h, k| h[k] = [ 0, 0 ] }
      depenses.includes(:poles).each do |ex|
        poles = ex.poles.to_a.presence || [ nil ]
        poles.each { |p| parts[p][0] += ex.amount_excl_vat_cents / poles.size; parts[p][1] += 1 }
      end
      recettes.includes(:pole).each { |rev| parts[rev.pole][0] += rev.amount_excl_vat_cents; parts[rev.pole][1] += 1 }
      parts.map { |pole, (cents, nb)| [ pole, cents, nb ] }.sort_by { |_, cents, _| -cents }
    end
  end

  # Par catégorie, en HTVA, les plus lourdes d'abord.
  def par_categorie
    @par_categorie ||= begin
      d = depenses.group(:category).pluck(:category, Arel.sql("SUM(amount_excl_vat_cents)"), Arel.sql("COUNT(*)"))
      r = recettes.group(:category).pluck(:category, Arel.sql("SUM(amount_excl_vat_cents)"), Arel.sql("COUNT(*)"))
      (d + r).group_by { |c, _, _| c.to_s }.map { |c, rows| [ c, rows.sum { _2.to_i }, rows.sum { _3.to_i } ] }
             .sort_by { |_, cents, _| -cents }
    end
  end

  # ── Mouvements bancaires ──────────────────────────────────────────────────
  # Ceux qui soldent ses pièces de la période…
  def mouvements_rapproches
    @mouvements_rapproches ||= Transaction
      .where(reconciled_document_type: "Expense", reconciled_document_id: depenses.select(:id))
      .or(Transaction.where(reconciled_document_type: "Revenue", reconciled_document_id: recettes.select(:id)))
      .includes(:cash_account).order(date: :desc, id: :desc).to_a
  end

  # …et ceux qui portent son nom mais attendent encore leur pièce : c'est là
  # que la page aide le rapprochement. La banque écrit la contrepartie à sa
  # façon (« NOTION LABS, INC. ») : un nom d'au moins 5 lettres se cherche donc
  # DANS le libellé ; plus court, il doit l'égaler (« SNCB » ne doit pas
  # attraper tout ce qui contient ces lettres).
  def mouvements_a_rapprocher
    return [] if noms.empty?
    @mouvements_a_rapprocher ||= begin
      conditions = noms.map do |n|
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
