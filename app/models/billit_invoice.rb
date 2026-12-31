# Une facture de VENTE Billit « à traiter » (2026-10-20, Michael : « quand une
# facture Billit est récupérée, l'utilisateur devrait pouvoir la transformer en
# recette ou l'attribuer à une recette existante »).
#
# Une facture émise sur Billit n'est pas toujours une recette nouvelle. Souvent,
# c'est le justificatif d'un paiement déjà en compta : un professionnel inscrit à
# une formation et payé par Stripe, une vente au comptoir (#730, octobre 2026).
# D'autres fois, c'est une vraie recette qui attend son virement. Aucune règle sur
# le titre ne tranche à coup sûr : la synchro dépose donc chaque facture ici, avec
# ses montants et son PDF, et une personne choisit l'un des deux gestes.
#
#   convert!(user)          → crée la recette (montants Billit tels quels)
#   attach_to!(revenue, user) → rattache à une recette existante : la recette
#                               reçoit le PDF et l'identifiant Billit, ses
#                               montants ne bougent pas
#
# Dans les deux cas, la recette porte ensuite le `billit_order_id` : la synchro
# ne la reproposera plus jamais.
#
# Les factures d'ACHAT reçues par Peppol suivent le même chemin (Michael,
# 2026-10-21 : « soit les transformer en dépenses, soit assigner une facture à
# une dépense existante pour qu'on ait le justificatif »). Une facture porte sa
# `direction` : `income` → recette, `cost` → dépense. La plupart des dépenses
# naissent du relevé bancaire, « à compléter avec la facture PDF » : la facture
# Peppol vient alors s'y rattacher (`BillitInvoice::ProposalsList`). Une facture
# déjà en compta autrement (encodée avant Peppol) peut être ÉCARTÉE, et remise
# dans la file d'un geste.
#
# 2026-10-29 — Billit est retiré (phase 4 de Billit → Recommand.eu) : plus de
# synchro. La table garde son nom et son historique (ventes et achats déjà
# reçus) ; les achats arrivent désormais par la boîte Recommand
# (`RecommandInbox`), sous la même clé `billit_order_id` (« doc_… »).
class BillitInvoice < ApplicationRecord
  STATUSES = %w[pending converted attached ignored].freeze
  KINDS = %w[invoice credit_note].freeze
  DIRECTIONS = %w[income cost].freeze
  # Proposées au rattachement : même TTC, sans identifiant Billit, à ±N jours.
  # Un an : la facture d'un pro arrive souvent des mois après son inscription
  # payée par Stripe (facture 37 du 06/10 pour une inscription de juin).
  CANDIDATE_DAYS = 365
  CANDIDATE_POOL = 60 # recettes au même montant relues avant de mettre le bon client devant
  DUPLICATE_DAYS = 10
  # Les catégories des pièces créées depuis la file (libellés système).
  REVENUE_CATEGORY = "Prestations de services".freeze
  EXPENSE_CATEGORY = "Achats".freeze

  belongs_to :hub
  belongs_to :revenue, optional: true
  belongs_to :expense, optional: true
  belongs_to :processed_by, class_name: "User", optional: true

  has_one_attached :document

  validates :billit_order_id, presence: true, uniqueness: { scope: :hub_id }
  validates :status, inclusion: { in: STATUSES }
  validates :kind, inclusion: { in: KINDS }
  validates :direction, inclusion: { in: DIRECTIONS }

  scope :income, -> { where(direction: "income") }
  scope :cost, -> { where(direction: "cost") }
  scope :pending, -> { where(status: "pending") }
  scope :processed, -> { where.not(status: "pending") }
  scope :recent, -> { order(order_date: :desc, id: :desc) }

  # Le geste n'est permis qu'une fois, et seulement si la facture attend encore.
  class AlreadyProcessed < StandardError; end
  class RevenueTaken < StandardError; end

  def pending? = status == "pending"
  def ignored? = status == "ignored"
  def credit_note? = kind == "credit_note"
  def cost? = direction == "cost"
  # Reçue par la boîte Recommand.eu (2026-10-29) plutôt que par Billit : la clé
  # est alors l'identifiant du document Recommand.
  def via_recommand? = billit_order_id.to_s.start_with?(RecommandInbox::PREFIX)

  # La pièce qui en est sortie (recette ou dépense).
  def piece = cost? ? expense : revenue

  # « Facture Billit 37 : Semisto Academy » : le libellé de la recette créée.
  # Un achat se nomme par son fournisseur : « UNDO SRL BV, facture 00716 ».
  def name
    return purchase_name if cost?

    label = credit_note? ? "Note de crédit Billit" : "Facture Billit"
    head = [ label, order_number.presence ].compact.join(" ")
    [ head, title.presence || counterparty.presence ].compact.join(" : ")
  end

  # Crée la pièce, aux montants Billit tels quels (une facture multi-taux ne se
  # reconstruit pas depuis un taux unique), et y attache le PDF.
  def convert!(user)
    raise AlreadyProcessed unless pending?
    return convert_to_expense!(user) if cost?

    transaction do
      revenue = hub.revenues.new(
        name: name, category: REVENUE_CATEGORY, vat_rate: vat_rate.presence || "21",
        payment_method: "bank_transfer", date: order_date || Date.current,
        external_ref: free_external_ref, billit_order_id: billit_order_id,
        status: paid? ? "received" : "confirmed",
        received_at: (paid_date || order_date if paid?)
      )
      revenue.preserve_totals = true
      revenue.amount_excl_vat_cents = amount_excl_vat_cents
      revenue.vat_cents = vat_cents
      revenue.total_incl_vat_cents = total_incl_vat_cents
      revenue.contact = client_contact!
      revenue.save!
      copy_document_to(revenue)
      processed!("converted", revenue, user)
      revenue
    end
  end

  # Rattache la facture à une recette déjà en compta : elle en devient le
  # justificatif. Les montants de la recette ne changent pas.
  #
  # Une DÉPENSE rattachée reçoit en plus ce que la facture sait mieux qu'elle :
  # son fournisseur (contact retrouvé ou créé) quand elle n'en a pas, et — si
  # son TTC est exactement celui de la facture — la ventilation TVA de Billit
  # (la dépense née du relevé bancaire portait un taux provisoire).
  def attach_to!(target, user)
    raise AlreadyProcessed unless pending?
    raise ActiveRecord::RecordNotFound unless target.hub_id == hub_id
    raise ActiveRecord::RecordNotFound unless target.is_a?(cost? ? Expense : Revenue)
    raise RevenueTaken if target.billit_order_id.present? && target.billit_order_id != billit_order_id

    transaction do
      attrs = { billit_order_id: billit_order_id }
      attrs[:external_ref] = free_external_ref if target.external_ref.blank?
      target.assign_attributes(attrs.compact)
      cost? ? complete_expense(target) : complete_revenue(target)
      target.save!
      copy_document_to(target)
      processed!("attached", target, user)
      target
    end
  end

  # Écarter : la facture est déjà en compta autrement (encodée à la main avant
  # Peppol, payée et justifiée par un autre document). Rien n'est créé ni touché ;
  # elle quitte la file et peut y revenir (`restore!`).
  def ignore!(user)
    raise AlreadyProcessed unless pending?
    update!(status: "ignored", processed_by: user, processed_at: Time.current)
  end

  def restore!
    raise AlreadyProcessed unless ignored?
    update!(status: "pending", processed_by: nil, processed_at: nil)
  end

  # Les dépenses proposées au rattachement d'un achat, notées et expliquées.
  def propositions(limit: 5) = ProposalsList.new(self).liste.first(limit)

  # Les recettes auxquelles la facture ressemble le plus : d'abord le doublon
  # probable de `best_guess` (numéro cité, client, date), puis
  # celles au même TTC, de la plus proche en date à la plus lointaine.
  #
  # Plusieurs recettes au même montant (dix inscriptions Stripe à 170 €) : celle
  # dont le CLIENT est celui de la facture passe devant (Michael, 2026-10-22),
  # d'où une réserve plus large que `limit` avant de trier.
  def candidates(limit: 5)
    scope = hub.revenues.where(billit_order_id: nil, total_incl_vat_cents: total_incl_vat_cents)
                        .includes(:contact, :reconciled_transactions)
    if order_date
      scope = scope.where(date: (order_date - CANDIDATE_DAYS)..(order_date + CANDIDATE_DAYS))
                   .order(Arel.sql(self.class.sanitize_sql_array([ "ABS(revenues.date - ?::date), revenues.id", order_date ])))
    end
    found = scope.limit(CANDIDATE_POOL).to_a
    best = best_guess
    found = [ best ] + found.reject { |r| r.id == best.id } if best
    same, other = found.partition { |revenue| same_client?(revenue) }
    (same + other).first(limit)
  end

  # Le client d'une recette, en clair : le contact lié, sinon l'e-mail laissé
  # dans le libellé d'une inscription reprise (« Inscription Stripe · … — e-mail »),
  # sinon la contrepartie du mouvement bancaire rapproché.
  def self.client_of(revenue)
    return revenue.contact.display_name if revenue.contact
    from_name = revenue.name.to_s.split(" — ").last if revenue.name.to_s.include?(" — ")
    return from_name.strip if from_name.to_s.include?("@")
    revenue.reconciled_transactions.map(&:counterpart).find { |c| c.present? && !c.match?(/\Astripe\z/i) }
  end

  # La recette est-elle celle du client de la facture ? Même e-mail, ou même
  # nom à la casse, aux accents et à l'ordre des mots près (« Girardin Arnaud »).
  def same_client?(revenue)
    contact = revenue.contact
    emails = [ contact&.email, self.class.client_of(revenue) ].compact.map { _1.to_s.strip.downcase }.select { _1.include?("@") }
    return true if counterparty_email.present? && emails.include?(counterparty_email.strip.downcase)

    mine = self.class.name_tokens(counterparty)
    return false if mine.empty?
    names = [ contact&.civil_name, contact&.organisation_name, self.class.client_of(revenue) ]
    names.any? { |n| (theirs = self.class.name_tokens(n)).any? && theirs == mine }
  end

  def self.name_tokens(text)
    I18n.transliterate(text.to_s).downcase.scan(/[a-z0-9]+/).sort
  end

  # La recherche libre de l'écran : nom, client, référence, montant.
  def search_candidates(query, limit: 10)
    return [] if query.blank?
    records = cost? ? hub.expenses : hub.revenues
    records.where(billit_order_id: nil).search(query).recent.limit(limit).to_a
  end

  # Le client d'une facture de VENTE dans les contacts du hub, pour le listing
  # clients annuel : d'abord par n° de TVA, puis par nom (organisation, puis
  # personne). Absent : créé en organisation seulement s'il a un n° de TVA — un
  # particulier n'entre pas dans le listing, inutile de créer sa fiche. Le n° de
  # TVA se pose sur un contact retrouvé qui n'en a pas.
  def client_contact!
    return @client_contact if defined?(@client_contact)
    return @client_contact = nil if counterparty.blank?

    vat = client_vat
    name = counterparty.squish
    found = vat && hub.contacts.where(vat_number: vat).first
    found ||= hub.contacts.organisations
                 .where("LOWER(unaccent(BTRIM(contacts.organisation_name))) = LOWER(unaccent(?))", name).first
    found ||= hub.contacts.people
                 .where("LOWER(unaccent(CONCAT_WS(' ', contacts.first_name, contacts.last_name))) = LOWER(unaccent(?))", name).first
    if found
      found.update!(vat_number: vat) if vat && found.vat_number.blank?
      return @client_contact = found
    end
    return @client_contact = nil unless vat

    @client_contact = hub.contacts.create!(kind: "organisation", organisation_name: name,
                                           email: counterparty_email.presence, vat_number: vat)
  end

  # Le n° de TVA du client, sauf s'il est celui d'une structure du hub : une
  # facture de vente ne peut pas avoir Semisto pour client.
  def client_vat
    vat = self.class.normalize_vat(counterparty_vat)
    return nil if vat.nil?
    hub.structures.any? { |structure| "BE#{structure.vat_digits}" == vat } ? nil : vat
  end

  private

  def purchase_name
    label = credit_note? ? "note de crédit" : "facture"
    head = counterparty.presence || title.presence || "Fournisseur"
    [ head, [ label, order_number.presence ].compact.join(" ") ].join(", ")
  end

  # La dépense, aux montants et aux taux Billit, au nom du fournisseur (retrouvé
  # ou créé), avec le PDF : puis la fiche à compléter (pôle, catégorie).
  def convert_to_expense!(user)
    transaction do
      record = hub.expenses.new(
        name: name, category: EXPENSE_CATEGORY,
        expense_type: "services_and_goods", vat_rate: vat_rate.presence || "21", billing_zone: "belgium",
        payment_type: "bank_transfer", invoice_date: order_date || Date.current,
        external_ref: free_external_ref.to_s, billit_order_id: billit_order_id,
        status: paid? ? "paid" : "ready_for_payment",
        payment_date: (paid_date || order_date if paid?)
      )
      complete_expense(record)
      record.save!
      copy_document_to(record)
      processed!("converted", record, user)
      record
    end
  end

  # ── Ce que la facture d'achat apprend à la dépense ─────────────────────────

  EU_COUNTRIES = %w[AT BE BG CY CZ DE DK EE ES FI FR GR HR HU IE IT LT LU LV MT NL PL PT RO SE SI SK].freeze

  # Fournisseur, puis (au même TTC) zone et TVA. Rien n'est sauvé ici.
  def complete_expense(expense)
    contact = supplier_contact!
    if contact && expense.supplier_contact_id.nil?
      expense.supplier_contact = contact
    end
    expense.supplier = counterparty if expense.supplier.blank? && counterparty.present?

    return unless expense.new_record? || expense.total_incl_vat_cents.to_i == total_incl_vat_cents

    zone = billing_zone
    expense.billing_zone = zone if zone
    apply_vat(expense)
  end

  # La zone de facturation, d'après le pays du fournisseur (inconnu : nil).
  def billing_zone
    return nil if counterparty_country.blank?
    return "belgium" if counterparty_country == "BE"
    EU_COUNTRIES.include?(counterparty_country) ? "intra_eu" : "extra_eu"
  end

  # Les montants de Billit font foi ; ses sous-totaux donnent le(s) taux. Deux
  # taux ou plus → une ligne par taux (dépense « multi »). Une TVA nulle chez un
  # fournisseur étranger reste une autoliquidation (« intracom »).
  def apply_vat(expense)
    options = hub.vat_rate_options
    rates = vat_groups.map { |g| hub_rate(g["rate"], options, expense) }

    expense.lines.each(&:mark_for_destruction)
    if vat_groups.size >= 2 && rates.all? && !credit_note?
      vat_groups.zip(rates).each do |group, rate|
        expense.lines.build(label: I18n.t("administratio.peppol_invoices.ligne_tva", taux: group["rate"]),
                            amount_excl_vat_cents: group["excl_cents"], vat_rate: rate)
      end
      expense.vat_rate = Expense::MULTI_RATE
    else
      expense.vat_rate = rates.first || hub_rate(vat_rate, options, expense) || expense.vat_rate
    end

    expense.preserve_totals = true
    expense.vat_included = false if expense.respond_to?(:vat_included=)
    expense.amount_excl_vat_cents = amount_excl_vat_cents
    expense.vat_cents = vat_cents
    expense.total_incl_vat_cents = total_incl_vat_cents
  end

  # « 21 » → « 21 » s'il est un taux du hub ; « 0 » → « intracom » chez un
  # fournisseur étranger (ou si la dépense l'était déjà), sinon « 0 »/« exempt ».
  def hub_rate(rate, options, expense)
    return nil if rate.blank?
    if rate.to_f.zero?
      return "intracom" if options.include?("intracom") && (billing_zone.in?(%w[intra_eu extra_eu]) || expense.vat_rate == "intracom")
      return "exempt" if expense.vat_rate == "exempt" && options.include?("exempt")
      return "0" if options.include?("0")
      return "exempt" if options.include?("exempt")
      return nil
    end
    options.find { |o| o.to_f == rate.to_f && o.match?(/\A[\d.]+\z/) }
  end

  # Le fournisseur dans les contacts du hub : d'abord par n° de TVA, puis par nom
  # d'organisation (sans casse ni accents). Absent : créé en organisation (Michael,
  # 2026-10-21 : « si le fournisseur n'existe pas, on le crée en tant
  # qu'organisation »). Le n° de TVA se pose sur un contact retrouvé qui n'en a pas.
  def supplier_contact!
    return @supplier_contact if defined?(@supplier_contact)
    return @supplier_contact = nil if counterparty.blank?

    vat = self.class.normalize_vat(counterparty_vat)
    found = vat && hub.contacts.where(vat_number: vat).first
    found ||= hub.contacts.organisations
                 .where("LOWER(unaccent(BTRIM(contacts.organisation_name))) = LOWER(unaccent(?))", counterparty.strip).first
    if found
      found.update!(vat_number: vat) if vat && found.vat_number.blank?
      return @supplier_contact = found
    end

    @supplier_contact = hub.contacts.create!(kind: "organisation", organisation_name: counterparty.strip,
                                             email: counterparty_email.presence, vat_number: vat)
  end

  # Le n° de TVA lu chez Billit, rangé comme sur un contact ; nil s'il n'est pas
  # valable (un contact refuserait de le porter).
  # Une recette rattachée reçoit son client quand elle n'en a pas. Elle en a un
  # (souvent la personne qui a payé) : on n'y touche pas, le listing le signalera
  # s'il lui manque un n° de TVA.
  def complete_revenue(revenue)
    revenue.contact ||= client_contact!
  end

  def self.normalize_vat(value)
    number = VatNumber.normalize(value)
    number if number && VatNumber.valid?(number)
  end

  # La recette encodée à la main qui est très probablement cette facture : SANS
  # identifiant de facture, au même TTC, et dès qu'un de ces indices concorde :
  #   1. le numéro (en `external_ref`, ou cité « Billit #33 » dans le nom) ;
  #   2. le client (contact ou nom de la recette) ;
  #   3. la date, à DUPLICATE_DAYS près (une saisie à la main ne nomme souvent ni
  #      le numéro ni le client : « Acompte pré-projet », Facture_33 en PDF).
  # Une recette qui cite un AUTRE numéro n'est jamais retenue sur la seule date.
  def best_guess
    total = total_incl_vat_cents.to_i.abs
    return nil if total.zero?

    scope = hub.revenues.where(billit_order_id: nil, total_incl_vat_cents: [ total, -total ])
    candidates = scope.to_a
    return nil if candidates.empty?

    by_number = candidates.detect { |record| (n = cited_number(record)) && same_number?(n, order_number) }
    return by_number if by_number

    if counterparty.present?
      by_name = scope.left_joins(:contact).where(
        "contacts.organisation_name ILIKE :n OR contacts.last_name ILIKE :n OR revenues.name ILIKE :like",
        n: counterparty, like: "%#{counterparty}%"
      ).first
      return by_name if by_name
    end

    date = order_date || Date.current
    candidates.detect { |record| record.date && (record.date - date).abs <= DUPLICATE_DAYS && cited_number(record).nil? }
  end

  # Le numéro qu'une recette manuelle revendique : son `external_ref`, sinon
  # « Billit #30 » / « Billit 30 » dans son nom (reprise du 20/07/2026).
  def cited_number(record)
    record.external_ref.to_s.strip.presence || record.name.to_s[/Billit\s*#?\s*([\w\/-]*\d)/i, 1]
  end

  # « 33 », « #33 » et « 2026-033 » désignent la même facture.
  def same_number?(a, b)
    return false if a.blank? || b.blank?
    return true if a.to_s.casecmp?(b.to_s)
    tail_a = a.to_s[/\d+\z/]
    tail_b = b.to_s[/\d+\z/]
    tail_a.present? && tail_b.present? && tail_a.to_i == tail_b.to_i
  end

  # La référence Billit, si aucune autre recette du hub ne la porte déjà.
  def free_external_ref
    return nil if order_number.blank?
    records = cost? ? hub.expenses : hub.revenues
    records.exists?(external_ref: order_number) ? nil : order_number
  end

  def copy_document_to(target)
    return unless document.attached?
    target.documents.attach(document.blob)
  end

  def processed!(new_status, target, user)
    link = cost? ? { expense: target } : { revenue: target }
    update!(status: new_status, processed_by: user, processed_at: Time.current, **link)
  end
end
