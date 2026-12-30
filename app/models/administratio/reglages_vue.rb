# v2 (A24) : les Réglages d'Administratif, tels que les écrans React les
# montrent. Quatre lectures, jumelles des écrans v1 :
#
#   • structures  (v1 `administratio/structures`) : les structures juridiques
#     du hub, leurs pièces, leur identité commerciale et ce qui manque pour un
#     devis ;
#   • categories  (v1 `administratio/finance_categories`) : le référentiel,
#     actives dans l'ordre de saisie, libellés hors liste, archivées ;
#   • coda        (v1 `administratio/coda_imports`) : les comptes bancaires,
#     l'historique des imports, un import (contrôle de solde, mouvements) et
#     l'aperçu d'un extrait (rien n'est écrit) ;
#   • journal     (API `administratio/journal`) : le journal des pièces du hub,
#     filtré, page par page, avec l'état de la chaîne d'empreintes.
module Administratio::ReglagesVue
  H = ApplicationController.helpers
  CHEMINS = Rails.application.routes.url_helpers

  # Les pièces que le journal connaît, l'association du hub qui les lit et
  # l'écran v2 qui les ouvre (nil : pas d'écran à ouvrir).
  PIECES = {
    "Expense" => [ :expenses, "/app/administration/expenses?record=%d" ],
    "Revenue" => [ :revenues, "/app/administration/revenues?record=%d" ],
    "Transaction" => [ :transactions, "/app/administration/transactions?record=%d" ],
    "MileageClaim" => [ :mileage_claims, "/app/administration/mileage?record=%d" ],
    "FiscalYear" => [ :fiscal_years, nil ],
    "VatDeclaration" => [ :vat_declarations, "/app/administration/vat" ]
  }.freeze
  TYPES_PIECE = { "Expense" => "Dépense", "Revenue" => "Recette", "Transaction" => "Mouvement",
                  "MileageClaim" => "Note de frais km", "FiscalYear" => "Exercice", "VatDeclaration" => "Déclaration TVA" }.freeze
  PAR_PAGE = 100
  QUOTING = { address: "l'adresse", email: "le courriel", enterprise_number: "le n° d'entreprise", iban: "l'IBAN" }.freeze

  module_function

  # ── Structures ─────────────────────────────────────────────────────────────

  def structures(hub)
    expenses = hub.expenses.group(:structure_id).count
    revenues = hub.revenues.group(:structure_id).count
    {
      structures: hub.structures.ordered.map { |s| structure(s, expenses[s.id].to_i, revenues[s.id].to_i) },
      regimes: Structure::VAT_REGIMES.map { |r| { cle: r, libelle: I18n.t("administratio.structures.regime.#{r}") } },
      liens: { messages_factures: "/app/administration/invoice-templates" }
    }
  end

  def structure(s, expenses, revenues)
    {
      id: s.id, name: s.name, default: s.default?, enterprise_number: s.enterprise_number,
      vat_regime: { cle: s.vat_regime, libelle: I18n.t("administratio.structures.regime.#{s.vat_regime}") },
      address: s.address, email: s.email, phone: s.phone, iban: s.iban, website: s.website, terms_url: s.terms_url,
      next_invoice_number: s.next_invoice_number, recommand_company_id: s.recommand_company_id,
      depenses: expenses, recettes: revenues,
      manquant: s.missing_for_quoting.map { |field| QUOTING.fetch(field, field.to_s) },
      # Le modèle refuse la suppression tant qu'une pièce, un compte ou un
      # registre légal y est rattaché (`Structure::REGISTRES`) : l'écran ne
      # l'offre pas.
      supprimable: s.deletable?
    }
  end

  # ── Catégories ─────────────────────────────────────────────────────────────

  def categories(hub)
    all = hub.finance_categories.ordered.to_a
    usage = FinanceCategory.usage_for(hub)
    active, archived = all.partition(&:enabled?)
    known = all.map { |c| c.label.downcase }
    outside_list = usage.reject { |key, _| known.include?(key) }.values.sort_by { |u| -(u[:expenses] + u[:revenues]) }
    {
      actives: active.each_with_index.map { |c, i| categorie(c, usage, premier: i.zero?, dernier: i == active.size - 1) },
      archivees: archived.each_with_index.map { |c, i| categorie(c, usage, premier: i.zero?, dernier: i == archived.size - 1) },
      hors_liste: outside_list.map do |u|
        side = if u[:expenses].positive? && u[:revenues].positive? then "both" elsif u[:expenses].positive? then "expense" else "revenue" end
        { libelle: u[:label], depenses: u[:expenses], recettes: u[:revenues], cote: side }
      end,
      cotes: FinanceCategory::KINDS.map { |k| { cle: k, libelle: I18n.t("administratio.finance_categories.kinds.#{k}") } }
    }
  end

  def categorie(c, usage, premier:, dernier:)
    u = usage.fetch(c.label.downcase, { expenses: 0, revenues: 0 })
    { id: c.id, label: c.label, kind: { cle: c.kind, libelle: I18n.t("administratio.finance_categories.kinds.#{c.kind}") },
      enabled: c.enabled, system: c.system?, depenses: u[:expenses], recettes: u[:revenues], premier: premier, dernier: dernier }
  end

  # « Catégorie renommée. 12 pièces ont suivi. 3 pièces gardent l'ancien libellé… »
  def message_categorie(outcome, key, **opts)
    sentences = [ I18n.t("administratio.finance_categories.flash.#{key}", **opts) ]
    sentences << I18n.t("administratio.finance_categories.flash.moved", count: outcome.moved) if outcome.moved.positive?
    sentences << I18n.t("administratio.finance_categories.flash.kept", count: outcome.kept) if outcome.kept.positive?
    sentences.join(" ")
  end

  # ── Import CODA ────────────────────────────────────────────────────────────

  def comptes_bancaires(hub) = hub.cash_accounts.where(kind: "bank").ordered

  def coda(hub)
    {
      comptes: comptes_bancaires(hub).map { |a| { id: a.id, nom: a.name, iban: a.iban.presence } },
      imports: hub.coda_imports.includes(:cash_account, :imported_by).recent.limit(50).map { |i| ligne_import(i) }
    }
  end

  def ligne_import(i)
    { id: i.id, quand: i.created_at.iso8601, compte: i.cash_account.name, fichier: i.filename.presence,
      periode: { du: i.old_balance_on, au: i.new_balance_on }, resultat: H.coda_import_result(i),
      controle: i.undone? ? nil : controle(i), par: i.imported_by&.display_name, defait: i.undone? }
  end

  def controle(i)
    gap = i.balance_gap_cents
    state = if gap.nil? then "inconnu" elsif gap.zero? then "ok" else "ecart" end
    { etat: state, ecart_cents: gap&.abs, grand_livre_cents: i.ledger_balance_cents }
  end

  def fiche_import(i)
    account = i.cash_account
    transactions = account.transactions.where(coda_import_id: i.id).or(account.transactions.where(id: i.adopted_transaction_ids)).order(:date, :id)
    ligne_import(i).merge(
      soldes: { ancien_le: i.old_balance_on, ancien_cents: i.old_balance_cents, nouveau_le: i.new_balance_on, nouveau_cents: i.new_balance_cents },
      cree: i.created_count,
      bloquants: i.undone? ? 0 : i.blocking_transactions.count,
      fichier_url: i.file.attached? ? CHEMINS.rails_blob_path(i.file, disposition: "attachment", only_path: true) : nil,
      mouvements: transactions.map do |tx|
        { id: tx.id, date: tx.date, montant_cents: tx.amount_cents, contrepartie: tx.counterpart.presence, memo: tx.memo.presence,
          cree: tx.coda_import_id == i.id, rapproche: tx.reconciled_document_id.present?, ecarte: tx.status == "ignored",
          url: format(PIECES["Transaction"][1], tx.id) }
      end
    )
  end

  def apercu(plan, account)
    st = plan.statement
    {
      compte: { id: account.id, nom: account.name },
      iban: st.iban.presence,
      iban_pose: account.iban.blank? && st.iban.present?,
      periode: { du: st.old_balance_on, au: st.new_balance_on },
      soldes: { ancien_cents: st.old_balance_cents, nouveau_cents: st.new_balance_cents },
      comptes: { create: plan.count(:create), adopt: plan.count(:adopt), skip: plan.count(:skip), ignored: plan.ignored_count },
      mouvements: plan.steps.map do |step|
        m = step.movement
        action = step.ignored ? :ignored : step.action
        { date: m.entry_date, montant_cents: m.amount_cents, contrepartie: m.counterparty_name.to_s.squish.presence,
          memo: m.memo.to_s.squish.presence, action: action.to_s, libelle: I18n.t("administratio.coda_imports.actions.#{action}") }
      end
    }
  end

  # ── Journal des pièces ─────────────────────────────────────────────────────

  def journal(hub, user, params)
    filters = filtres_journal(params)
    scope = FinanceAuditEvent.visible_to(user, hub)
    scope = scope.where(auditable_type: filters[:type]) if filters[:type]
    scope = scope.where(action: filters[:geste]) if filters[:geste]
    scope = scope.where(created_at: filters[:du].beginning_of_day..) if filters[:du]
    scope = scope.where(created_at: ..filters[:au].end_of_day) if filters[:au]
    offset = [ params[:offset].to_i, 0 ].max
    total = scope.count
    events = scope.includes(:structure).order(sequence: :desc).offset(offset).limit(PAR_PAGE).to_a
    existing = existants(hub, events)
    broken = FinanceAuditEvent.verify_chain(hub)
    {
      filtres: filters.transform_values { |v| v&.to_s },
      options: {
        types: TYPES_PIECE.map { |key, label| { cle: key, libelle: label } },
        gestes: FinanceAuditEvent::ACTIONS.map { |a| { cle: a, libelle: I18n.t("finance_audit.actions.#{a}") } }
      },
      chaine: { intacte: broken.nil?, premiere_rompue: broken&.sequence },
      total: total,
      page: { offset: offset, par_page: PAR_PAGE, precedent: offset.positive? ? [ offset - PAR_PAGE, 0 ].max : nil,
              suivant: offset + PAR_PAGE < total ? offset + PAR_PAGE : nil },
      evenements: events.map { |ev| evenement(ev, existing) }
    }
  end

  def filtres_journal(params)
    day = ->(v) { v.present? ? (Date.iso8601(v.to_s) rescue nil) : nil }
    { type: (params[:type] if TYPES_PIECE.key?(params[:type].to_s)),
      geste: (params[:intent] if FinanceAuditEvent::ACTIONS.include?(params[:intent].to_s)),
      du: day.(params[:since]), au: day.(params[:until]) }
  end

  # Les pièces encore là (une pièce supprimée garde ses lignes, sans lien).
  def existants(hub, events)
    events.group_by(&:auditable_type).to_h do |type, evs|
      assoc = PIECES.dig(type, 0)
      ids = assoc ? hub.public_send(assoc).where(id: evs.map(&:auditable_id).uniq).pluck(:id).to_set : Set.new
      [ type, ids ]
    end
  end

  def evenement(ev, existing)
    changes = ev.action == "created" ? [] : H.journal_changes(ev).reject { |label, _a, _b| label == H.journal_field_label("documents") }
    template = PIECES.dig(ev.auditable_type, 1)
    present = existing.fetch(ev.auditable_type, Set.new).include?(ev.auditable_id)
    {
      id: ev.id, sequence: ev.sequence, action: ev.action, libelle: H.journal_action_label(ev),
      quand: ev.created_at.iso8601, qui: court(H.journal_actor(ev)), source: H.journal_source_label(ev),
      piece: { type: ev.auditable_type, type_libelle: TYPES_PIECE.fetch(ev.auditable_type, ev.auditable_type),
               reference: ev.piece_reference.presence && court(ev.piece_reference), id: ev.auditable_id,
               url: present && template ? format(template, ev.auditable_id) : nil },
      structure: ev.structure&.name,
      changements: changes.map { |label, before, after| { champ: court(label), avant: court(before), apres: court(after) } },
      motif: ev.reason.presence && court(ev.reason),
      documents: H.journal_documents(ev).map do |name, blob|
        { nom: court(name), url: blob && CHEMINS.rails_blob_path(blob, disposition: "inline", only_path: true) }
      end
    }
  end

  def court(text) = text.to_s.tr("\u2014", "–")
end
