# Administratio — une FACTURE DE VENTE émise depuis My Semisto (2026-10-27,
# Michael : « on passe de Billit à Recommand.eu ; les factures PDF seront
# générées directement dans Administratif »).
#
# Deux temps, comme la loi le veut :
#
#   brouillon → on écrit, on corrige, on supprime : rien n'existe encore ;
#   émise     → numéro légal attribué (suite continue par structure, sans trou :
#               le numéro n'est pris qu'à l'émission, sous verrou), client figé,
#               PDF produit. Plus rien ne bouge : une erreur se corrige par une
#               note de crédit.
#
# Une facture justifie une RECETTE. Deux chemins :
#   • facture nouvelle → l'émission crée la recette, aux montants de la facture ;
#   • facture d'une recette déjà en compta (inscription payée par Stripe, vente
#     au comptoir : le cas le plus courant chez Billit) → l'émission attache le
#     PDF à cette recette, dont les montants ne changent pas.
class SalesInvoice < ApplicationRecord
  require "bigdecimal"
  require "bigdecimal/util"

  KINDS = %w[invoice credit_note].freeze
  STATUSES = %w[draft issued].freeze
  PAYMENT_DAYS = 30
  REVENUE_CATEGORY = "Prestations de services".freeze
  # Ce qui peut encore changer sur une facture émise : ses liens de compta et
  # le suivi de son envoi.
  DELIVERY_ATTRIBUTES = %w[sent_at sent_by_id delivery_channel delivery_address delivery_status deliveries
                           recommand_document_id delivery_error delivery_checked_at].freeze
  MUTABLE_WHEN_ISSUED = (%w[revenue_id pole_id updated_at] + DELIVERY_ATTRIBUTES).freeze
  DELIVERY_STATUSES = %w[pending delivered failed].freeze

  class NotIssuable < StandardError
    attr_reader :reasons

    def initialize(reasons)
      @reasons = reasons
      super(reasons.to_sentence)
    end
  end

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :structure
  belongs_to :contact, optional: true
  belongs_to :revenue, optional: true
  belongs_to :pole, optional: true
  belongs_to :credited_invoice, class_name: "SalesInvoice", optional: true
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :issued_by, class_name: "User", optional: true
  belongs_to :sent_by, class_name: "User", optional: true

  has_many :credit_notes, -> { order(:id) }, class_name: "SalesInvoice", foreign_key: :credited_invoice_id,
           inverse_of: :credited_invoice, dependent: :restrict_with_error
  has_many :lines, -> { order(:position, :id) }, class_name: "SalesInvoiceLine",
           dependent: :destroy, inverse_of: :sales_invoice
  accepts_nested_attributes_for :lines, allow_destroy: true,
    reject_if: ->(attrs) { attrs["id"].blank? && attrs["description"].blank? && attrs["unit_price_euros"].blank? && attrs["_destroy"].blank? }

  has_one_attached :pdf

  # La catégorie de la recette que l'émission crée, quand elle n'est pas celle
  # d'une prestation (2026-12-15 : une commande entreprise de bons-cadeaux
  # range sa recette en « Bons-cadeaux », comme une vente Stripe).
  attr_accessor :revenue_category

  before_validation -> { self.structure ||= Structure.default_for(hub) if hub }
  before_validation :compute_totals

  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validates :title, presence: true
  validates :number, uniqueness: { scope: :structure_id }, allow_nil: true
  validate :same_hub
  validate :credited_invoice_fits, if: :credit_note?
  validate :frozen_once_issued, on: :update
  before_destroy :only_drafts_are_destroyed

  scope :drafts, -> { where(status: "draft") }
  scope :issued, -> { where(status: "issued") }
  scope :recent, -> { order(Arel.sql("COALESCE(sales_invoices.issue_date, sales_invoices.created_at::date) DESC"), id: :desc) }
  scope :search, ->(q) {
    next all if q.blank?
    pattern = "%#{sanitize_sql_like(q.strip)}%"
    left_joins(:contact).where(
      "sales_invoices.title ILIKE :p OR sales_invoices.buyer_name ILIKE :p OR CAST(sales_invoices.number AS text) = :n " \
      "OR contacts.organisation_name ILIKE :p OR CONCAT_WS(' ', contacts.first_name, contacts.last_name) ILIKE :p",
      p: pattern, n: q.strip.delete_prefix("#")
    )
  }

  def draft? = status == "draft"
  def sent? = sent_at.present?
  def issued? = status == "issued"
  def credit_note? = kind == "credit_note"

  # Le numéro tel qu'il s'imprime et voyage sur Peppol.
  def reference = number&.to_s

  # « Facture 39 · Conception de votre jardin-forêt » (brouillon : sans numéro).
  def label
    head = I18n.t(credit_note? ? "administratio.sales_invoices.kind.credit_note" : "administratio.sales_invoices.kind.invoice")
    head = [ head, reference ].compact.join(" ")
    [ head, title.presence ].compact.join(" · ")
  end

  # Le client tel qu'il sera (brouillon : depuis le contact) ou tel qu'il a été
  # figé (émise). Une note de crédit garde le client de la facture qu'elle cite.
  def buyer
    return snapshot_buyer if issued? || (credit_note? && credited_invoice)
    contact ? buyer_from(contact) : snapshot_buyer
  end

  # La communication structurée belge (+++123/4567/89012+++) : le numéro sur 10
  # chiffres, suivi de son reste modulo 97 (97 quand il est nul). Elle laisse le
  # rapprochement reconnaître le virement sans lire un libellé.
  def structured_communication
    return nil unless number && !credit_note?
    base = format("%010d", number)
    check = base.to_i % 97
    digits = "#{base}#{format("%02d", check.zero? ? 97 : check)}"
    "+++#{digits[0, 3]}/#{digits[3, 4]}/#{digits[7, 5]}+++"
  end

  # Ventilation par taux : [{ rate:, base_cents:, vat_cents: }], taux décroissant.
  #
  # Prix HT (défaut) : base = somme des HT des lignes, TVA = base × taux.
  # Prix TTC (`prices_include_vat`, 2026-10-28, Michael : « un kit à 49 € TTC
  # sortait à 48,99 ou 49,01 ») : le TTC du taux se garde au cent près, la base
  # en est tirée (`VatSplit.from_gross`) et TVA = TTC − base.
  def vat_breakdown
    active_lines.group_by(&:vat_rate).map do |rate, group|
      percent = group.first.rate_percent
      if prices_include_vat?
        base, vat = VatSplit.from_gross(group.sum(&:gross_cents), rate)
      else
        base = group.sum(&:net_cents)
        vat = (base * percent / 100).round
      end
      { rate: rate, percent: percent, base_cents: base, vat_cents: vat }
    end.sort_by { -_1[:percent] }
  end

  # En prix TTC, le HT de chaque ligne : sa part de la base de son taux, arrondie
  # au cent ; l'écart d'arrondi va à la plus grosse ligne, si bien que la somme
  # des lignes égale TOUJOURS la base (Peppol le vérifie).
  def distribute_line_nets!
    active_lines.each { _1.net_override_cents = nil }
    unless prices_include_vat?
      active_lines.each { |line| line.amount_excl_vat_cents = line.entered_total_cents } # revenir du TTC recalcule tout
      return
    end

    vat_breakdown.each do |g|
      group = active_lines.select { _1.vat_rate == g[:rate] }
      group.each { |line| line.net_override_cents = VatSplit.from_gross(line.gross_cents, g[:rate]).first }
      gap = g[:base_cents] - group.sum(&:net_override_cents)
      group.max_by(&:gross_cents).net_override_cents += gap unless gap.zero?
      # Posé aussi sur la colonne : une ligne inchangée ne repasse pas par sa
      # validation, mais sa part a pu bouger avec ses voisines.
      group.each { |line| line.amount_excl_vat_cents = line.net_override_cents }
    end
  end

  # 2026-10-29 — la NOTE DE CRÉDIT (Michael : « occupe-toi des notes de
  # crédit »). Une facture émise ne se corrige plus : on l'annule, en tout ou en
  # partie, par une note de crédit qui la cite. Le brouillon reprend ses lignes,
  # son client et son mode de prix ; on retire ce qui ne doit pas être crédité.
  # Elle prend son numéro dans la MÊME suite que les factures (une seule suite
  # continue par structure, sans trou).
  def build_credit_note(user = nil)
    raise ArgumentError, "seule une facture émise se crédite" unless issued? && !credit_note?

    note = hub.sales_invoices.new(
      kind: "credit_note", credited_invoice: self, structure: structure, contact: contact, pole: pole,
      title: title, buyer_reference: buyer_reference, prices_include_vat: prices_include_vat, created_by: user
    )
    note.assign_attributes(snapshot_attributes(buyer))
    lines.each do |line|
      note.lines.build(kind: line.kind, description: line.description, quantity: line.quantity, unit_price_cents: line.unit_price_cents,
                       vat_rate: line.vat_rate, position: line.position, advance_revenue_id: line.advance_revenue_id)
    end
    note
  end

  # 2026-11-27 — DUPLIQUER une facture (Michael : « refaire une facture quasi
  # identique : reprendre le client, le libellé, les lignes, puis adapter »).
  # Rend un BROUILLON neuf, non enregistré, à poser dans le formulaire de
  # création : client, structure, pôle, objet, référence client, note, mode de
  # prix et toutes les lignes (prix compris : la facture est « quasi
  # identique »). Ce qui n'appartient qu'à l'original ne suit pas : numéro,
  # dates (posées à l'émission), recette, PDF, envoi. Une note de crédit ne se
  # duplique pas : elle n'a de sens que liée à la facture qu'elle annule.
  def duplicata(user = nil)
    raise ArgumentError, "une note de crédit ne se duplique pas" if credit_note?

    copy = hub.sales_invoices.new(
      kind: "invoice", status: "draft", structure: structure, contact: contact, pole: pole, title: title,
      buyer_reference: buyer_reference, note: note, prices_include_vat: prices_include_vat, created_by: user
    )
    # Un acompte déduit n'appartient qu'à la facture qui le solde.
    lines.reject(&:advance?).each do |line|
      copy.lines.build(kind: line.kind, description: line.description, quantity: line.quantity,
                       unit_price_cents: line.unit_price_cents, vat_rate: line.vat_rate, position: line.position)
    end
    copy
  end

  # Ce qui reste à créditer : le TTC de la facture moins ses notes de crédit
  # émises (hors celle-ci).
  def creditable_cents
    total_incl_vat_cents.to_i - credit_notes.issued.sum(:total_incl_vat_cents)
  end

  # Ce qui empêche d'émettre, en clair (vide = émissible).
  def issue_blockers(on: nil) = issue_blocker_entries(on: on).map(&:last)

  # Les mêmes, avec leur clé (`no_lines`, `no_client`…) : l'API les rend comme
  # codes nommés, l'écran n'en lit que le texte. `on` : la date d'émission
  # prévue quand le brouillon n'en porte pas (défaut aujourd'hui).
  def issue_blocker_entries(on: nil)
    t = ->(key, **opts) { [ key.to_s, I18n.t("administratio.sales_invoices.blockers.#{key}", **opts) ] }
    reasons = []
    reasons << t.(:not_draft) unless draft?
    reasons << t.(:no_lines) if active_lines.empty?
    reasons << t.(:no_total) unless total_incl_vat_cents.to_i.positive?
    reasons << t.(:advance_exceeds) if vat_breakdown.any? { _1[:base_cents].negative? }
    reasons << t.(:advance_already_deducted) if !credit_note? && advance_overdrawn?
    b = buyer
    reasons << t.(:no_client) if b[:name].blank?
    # L'adresse n'est exigée que d'un client avec un n° d'entreprise (Peppol, et
    # Recommand la réclame). Un particulier peut n'en avoir aucune : sa facture
    # part par email depuis My Semisto (2026-11-03, Michael).
    if b[:vat_number].present? && (b[:street].blank? || b[:postal_code].blank? || b[:city].blank?)
      reasons << t.(:no_address)
    end
    if credit_note?
      credited = credited_invoice
      if credited.nil?
        reasons << t.(:no_credited_invoice)
      elsif total_incl_vat_cents.to_i > credited.creditable_cents
        reasons << t.(:exceeds_credited,
                         amount: ActiveSupport::NumberHelper.number_to_currency(credited.creditable_cents / 100.0, unit: "€", format: "%n %u",
                                                                                separator: ",", delimiter: " "))
      end
    else
      reasons << t.(:no_iban) if structure&.iban.blank?
    end
    if draft?
      date = effective_issue_date(on)
      # L'exercice clôturé de la structure : la recette ne pourrait pas y entrer.
      # Le même contrôle sert l'écran v1 et l'API.
      if (fiscal_year = FiscalYear.closed_covering(structure_id, date))
        reasons << [ "fiscal_year_closed", I18n.t("activerecord.errors.messages.fiscal_year_closed",
                                                  label: fiscal_year.label, structure: fiscal_year.structure.name) ]
      end
      # Pas d'émission datée dans le futur : une telle facture bloquerait toute
      # la suite de la structure (date_anterieure) jusqu'à ce jour-là.
      reasons << t.(:date_future, date: I18n.l(date)) if date > Date.current
      # La numérotation suit les dates : pas d'émission datée avant la dernière
      # facture (ou note de crédit) émise par la structure.
      if (last = last_issued_date) && date < last
        reasons << t.(:date_anterieure, date: I18n.l(date), derniere: I18n.l(last))
      end
    end
    reasons
  end

  # La date que prendra l'émission : celle du brouillon, sinon `on`, sinon aujourd'hui.
  def effective_issue_date(on = nil) = issue_date || on || Date.current

  # La date de la dernière pièce émise par la même structure (suite continue).
  def last_issued_date
    return if structure_id.nil?
    SalesInvoice.where(structure_id: structure_id, status: "issued").where.not(id: id).maximum(:issue_date)
  end

  def issuable? = issue_blockers.empty?

  # 2026-12-01 : les ACOMPTES qu'on peut déduire : les recettes du client (une
  # facture d'acompte émise ici ou chez Billit, un paiement enregistré), hors la
  # recette de cette facture-ci, la plus récente d'abord.
  #
  # 2026-12-02 : seulement celles dont il RESTE quelque chose à déduire, et pas
  # la recette d'une facture de solde (une facture qui déduit elle-même un
  # acompte n'en est pas un). Un acompte déjà déduit par une facture émise ne se propose plus (sauf ce qu'une
  # note de crédit sur cette facture a rendu). Une déduction partielle laisse le
  # reste à déduire sur une facture suivante.
  ADVANCE_LIMIT = 50
  ADVANCE_BATCH = 100

  def self.advance_candidates(hub, contact_id, except_revenue_id: nil)
    return [] if contact_id.blank?
    # Une facture de solde (qui déduit elle-même un acompte) n'est pas un acompte.
    balances = SalesInvoice.where(kind: "invoice").where.not(revenue_id: nil)
                         .where(id: SalesInvoiceLine.where(kind: "advance").select(:sales_invoice_id)).select(:revenue_id)
    scope = hub.revenues.where(contact_id: contact_id).where.not(status: "draft").where("total_incl_vat_cents > 0")
               .where.not(id: except_revenue_id).where.not(id: balances).includes(:lines).recent
    # Les 50 plus récentes AVEC un reste : le reste se filtre avant la limite
    # (relecture compta #83), par paquets, quelques requêtes par paquet.
    chosen = []
    (0..).step(ADVANCE_BATCH) do |departure|
      revenues = scope.offset(departure).limit(ADVANCE_BATCH).to_a
      leftovers = advance_remaining(revenues)
      chosen.concat(revenues.select { |r| leftovers.any? { |(id, _), cents| id == r.id && cents.positive? } })
      break if chosen.size >= ADVANCE_LIMIT || revenues.size < ADVANCE_BATCH
    end
    chosen.first(ADVANCE_LIMIT)
  end

  # La base d'un acompte par taux : [taux, HT, TVA] (les lignes de la recette,
  # sinon la recette elle-même).
  def self.advance_bases(revenue)
    groups = if revenue.lines.any?
      revenue.lines.group_by(&:vat_rate).map { |rate, ls| [ rate.to_s, ls.sum(&:amount_excl_vat_cents), ls.sum(&:vat_cents) ] }
    else
      [ [ revenue.vat_rate.to_s, revenue.amount_excl_vat_cents.to_i, revenue.vat_cents.to_i ] ]
    end
    groups.select { _2.to_i.positive? }
  end

  # Ce qui a déjà été déduit, par [recette, taux], en HT : les lignes d'acompte
  # des factures ÉMISES, moins celles des notes de crédit émises qui les
  # annulent. Une requête pour toutes les recettes.
  def self.advance_deducted(revenue_ids)
    return {} if revenue_ids.empty?
    SalesInvoiceLine.joins(:sales_invoice)
                    .where(kind: "advance", advance_revenue_id: revenue_ids, sales_invoices: { status: "issued" })
                    .group(:advance_revenue_id, :vat_rate, "sales_invoices.kind")
                    .sum(:amount_excl_vat_cents)
                    .each_with_object(Hash.new(0)) do |((id, rate, kind), cents), acc|
                      acc[[ id, rate.to_s ]] += kind == "credit_note" ? -cents.abs : cents.abs
                    end
  end

  # Le reste à déduire, par [recette, taux], en HT.
  def self.advance_remaining(revenues)
    deducted = advance_deducted(revenues.map(&:id))
    revenues.each_with_object({}) do |r, acc|
      advance_bases(r).each { |rate, net, _| acc[[ r.id, rate ]] = net - deducted[[ r.id, rate ]] }
    end
  end

  # Les lignes d'acompte tirées d'une recette : une par taux de TVA, pour ce
  # qui RESTE à déduire, au HT (ou au TTC si la facture est saisie TVAC),
  # libellées d'après la pièce.
  # `leftovers` : `advance_remaining` déjà lu pour toute une liste (une requête).
  def self.advance_lines_for(revenue, prices_include_vat: false, leftovers: nil)
    leftovers ||= advance_remaining([ revenue ])
    label = advance_label(revenue)
    advance_bases(revenue).filter_map do |rate, net, vat|
      remainder = leftovers[[ revenue.id, rate ]].to_i
      next unless remainder.positive?
      ttc = remainder == net ? net + vat : (remainder * (net + vat).to_r / net).round
      { kind: "advance", description: label, quantity: 1, vat_rate: rate, advance_revenue_id: revenue.id,
        unit_price_cents: prices_include_vat ? ttc : remainder }
    end
  end

  # Ce brouillon déduit-il plus que ce qui reste d'un acompte, à un taux ? Ses
  # propres lignes d'acompte comptent ensemble. Un cent de tolérance par taux :
  # en prix TTC, le HT d'une ligne est réparti et peut s'écarter d'un cent.
  def advance_overdrawn?
    cites = lines.reject(&:marked_for_destruction?).select { |l| l.advance? && l.advance_revenue_id }
    return false if cites.empty?
    revenues = hub.revenues.where(id: cites.map(&:advance_revenue_id).uniq).includes(:lines).to_a
    leftovers = self.class.advance_remaining(revenues)
    cites.group_by { |l| [ l.advance_revenue_id, l.vat_rate.to_s ] }.any? do |key, ls|
      ls.sum { |l| l.amount_excl_vat_cents.to_i.abs } > leftovers[key].to_i + 1
    end
  end

  # « Acompte déjà facturé : facture 41 du 12/11/2026 » (sinon la pièce R-…).
  def self.advance_label(revenue)
    invoice = revenue.sales_invoices.issued.where(kind: "invoice").first
    ref = if invoice then I18n.t("administratio.sales_invoices.advance.ref_invoice", number: invoice.reference)
    elsif revenue.external_ref.present? then I18n.t("administratio.sales_invoices.advance.ref_invoice", number: revenue.external_ref)
    else revenue.try(:piece_reference).presence || revenue.name
    end
    date = revenue.date && I18n.l(revenue.date)
    I18n.t("administratio.sales_invoices.advance.label", ref: [ ref, (I18n.t("administratio.sales_invoices.advance.of_date", date: date) if date) ].compact.join(" "))
  end

  # Les factures d'acompte citées (Peppol : BillingReference).
  def advance_invoice_references
    ids = lines.select(&:advance?).filter_map(&:advance_revenue_id).uniq
    return [] if ids.empty?
    SalesInvoice.issued.where(kind: "invoice", revenue_id: ids).map { { id: _1.reference, issueDate: _1.issue_date&.iso8601 } }
  end

  # Les lignes dans l'ordre choisi (`position`), même chargées en mémoire juste
  # après une modification : celles du formulaire gardent l'ordre de saisie.
  def ordered_lines
    lines.reject(&:marked_for_destruction?).each_with_index.sort_by { |line, i| [ line.position.to_i, i ] }.map(&:first)
  end

  # Émettre : numéro pris sous verrou de la structure (deux émissions simultanées
  # ne peuvent pas recevoir le même numéro, et la facture est relue sous verrou, et un échec plus loin rend le numéro
  # par le rollback : jamais de trou), client figé, recette créée ou complétée,
  # PDF attaché à la facture ET à la recette.
  def issue!(user, on: Date.current)
    blockers = issue_blockers(on: on)
    raise NotIssuable, blockers if blockers.any?

    transaction do
      structure.lock!
      # Sous verrou de la structure, on relit le statut de la facture elle-même :
      # une instance périmée (double POST /emettre) croit encore à un brouillon,
      # et un second passage prendrait un numéro de plus (trou) et écrirait une
      # seconde recette. L'ordre des verrous (structure puis facture) est le même
      # partout, donc pas d'interblocage.
      unless self.class.unscoped.lock.where(id: id).pick(:status) == "draft"
        raise NotIssuable, [ I18n.t("administratio.sales_invoices.blockers.not_draft") ]
      end
      # Sous verrou (la structure et les recettes d'acompte citées) : une autre
      # facture a pu déduire le même acompte entre-temps.
      if !credit_note? && (ids = lines.select(&:advance?).filter_map(&:advance_revenue_id).uniq).any?
        Revenue.where(id: ids).order(:id).lock.to_a
        raise NotIssuable, [ I18n.t("administratio.sales_invoices.blockers.advance_already_deducted") ] if advance_overdrawn?
      end
      # Sous le verrou : une émission concurrente a pu dater plus tard entre-temps.
      if (last = last_issued_date) && effective_issue_date(on) < last
        raise NotIssuable, [ I18n.t("administratio.sales_invoices.blockers.date_anterieure",
                                    date: I18n.l(effective_issue_date(on)), derniere: I18n.l(last)) ]
      end
      self.number = structure.next_invoice_number
      structure.update!(next_invoice_number: number + 1)
      assign_attributes(snapshot_attributes(buyer))
      self.issue_date ||= on
      self.due_date ||= issue_date + PAYMENT_DAYS unless credit_note?
      self.status = "issued"
      self.issued_at = Time.current
      self.issued_by = user
      save!
      record_revenue!
      attach_pdf!
    end
    self
  end

  def pdf_filename
    base = I18n.t(credit_note? ? "administratio.sales_invoices.pdf.filename_credit_note" : "administratio.sales_invoices.pdf.filename")
    "#{base}-#{reference || "brouillon"}.pdf"
  end

  # Pré-remplit un brouillon depuis une recette déjà en compta : client, objet,
  # une ligne par taux, aux montants de la recette.
  def prefill_from(revenue)
    self.revenue = revenue
    self.structure = revenue.structure
    self.contact = revenue.contact || contact
    self.pole = revenue.pole
    self.title = revenue.name
    source = revenue.lines.any? ? revenue.lines.map { [ _1.label.presence || revenue.name, _1.amount_excl_vat_cents, _1.vat_rate ] } :
                                  [ [ revenue.name, revenue.amount_excl_vat_cents, revenue.vat_rate ] ]
    source.each_with_index do |(label, cents, rate), index|
      lines.build(description: label, quantity: 1, unit_price_cents: cents, vat_rate: rate, position: index)
    end
    self
  end

  private

  # Les lignes facturées : un séparateur ne compte dans aucun total.
  def active_lines = lines.reject { _1.marked_for_destruction? || _1.section? }

  def compute_totals
    distribute_line_nets!
    breakdown = vat_breakdown
    self.amount_excl_vat_cents = breakdown.sum { _1[:base_cents] }
    self.vat_cents = breakdown.sum { _1[:vat_cents] }
    self.total_incl_vat_cents = amount_excl_vat_cents + vat_cents
  end

  def buyer_from(c)
    { name: c.civil_name.to_s, vat_number: c.vat_number.to_s.gsub(/[\s.]/, "").upcase, street: c.street.to_s,
      postal_code: c.postal_code.to_s, city: c.city.to_s, country: c.country.presence || "BE", email: c.email.to_s }
  end

  def snapshot_buyer
    { name: buyer_name, vat_number: buyer_vat_number, street: buyer_street, postal_code: buyer_postal_code,
      city: buyer_city, country: buyer_country.presence || "BE", email: buyer_email }
  end

  def snapshot_attributes(b) = b.transform_keys { :"buyer_#{_1}" }

  # Une note de crédit crée une recette NÉGATIVE (comme les notes de crédit
  # Billit) : la facture et sa note s'annulent en comptabilité et en TVA.
  def record_revenue!
    if revenue
      revenue.update!(contact: revenue.contact || contact)
    else
      sign = credit_note? ? -1 : 1
      created = hub.revenues.new(
        name: label, category: revenue_category.presence || REVENUE_CATEGORY, structure: structure, contact: contact, pole: pole,
        date: issue_date, status: "confirmed", payment_method: "bank_transfer",
        external_ref: (hub.revenues.exists?(external_ref: reference) ? nil : reference)
      )
      breakdown = vat_breakdown
      if breakdown.size > 1
        breakdown.each { |g| created.lines.build(label: I18n.t("administratio.sales_invoices.vat_line", rate: g[:rate]), amount_euros: sign * g[:base_cents] / 100.0, vat_rate: g[:rate]) }
      else
        created.vat_rate = breakdown.first[:rate]
      end
      created.preserve_totals = true
      created.amount_excl_vat_cents = sign * amount_excl_vat_cents
      created.vat_cents = sign * vat_cents
      created.total_incl_vat_cents = sign * total_incl_vat_cents
      created.save!
      update_columns(revenue_id: created.id)
      self.revenue = created
    end
  end

  def attach_pdf!
    data = SalesInvoicePdf.new(self).render
    pdf.attach(io: StringIO.new(data), filename: pdf_filename, content_type: "application/pdf")
    revenue.documents.attach(io: StringIO.new(data), filename: pdf_filename, content_type: "application/pdf")
  end

  def same_hub
    errors.add(:structure, :invalid) if structure && structure.hub_id != hub_id
    errors.add(:contact, :invalid) if contact && contact.hub_id != hub_id
    errors.add(:revenue, :invalid) if revenue && revenue.hub_id != hub_id
  end

  def credited_invoice_fits
    return errors.add(:credited_invoice, :blank) unless credited_invoice
    ok = credited_invoice.issued? && !credited_invoice.credit_note? && credited_invoice.hub_id == hub_id &&
         credited_invoice.structure_id == structure_id
    errors.add(:credited_invoice, :invalid) unless ok
  end

  def frozen_once_issued
    return unless status_was == "issued"
    changed = changed_attributes.keys - MUTABLE_WHEN_ISSUED
    errors.add(:base, :issued_invoice_frozen) if changed.any?
  end

  def only_drafts_are_destroyed
    return if draft?
    errors.add(:base, :issued_invoice_frozen)
    throw :abort
  end
end
