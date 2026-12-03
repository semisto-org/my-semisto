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
    "Expense" => [ :expenses, "/app/administratif/depenses?piece=%d" ],
    "Revenue" => [ :revenues, "/app/administratif/recettes?piece=%d" ],
    "Transaction" => [ :transactions, "/app/administratif/mouvements?piece=%d" ],
    "MileageClaim" => [ :mileage_claims, "/app/administratif/frais-km?piece=%d" ],
    "FiscalYear" => [ :fiscal_years, nil ],
    "VatDeclaration" => [ :vat_declarations, "/app/administratif/tva" ]
  }.freeze
  TYPES_PIECE = { "Expense" => "Dépense", "Revenue" => "Recette", "Transaction" => "Mouvement",
                  "MileageClaim" => "Note de frais km", "FiscalYear" => "Exercice", "VatDeclaration" => "Déclaration TVA" }.freeze
  PAR_PAGE = 100
  QUOTING = { address: "l'adresse", email: "le courriel", enterprise_number: "le n° d'entreprise", iban: "l'IBAN" }.freeze

  module_function

  # ── Structures ─────────────────────────────────────────────────────────────

  def structures(hub)
    depenses = hub.expenses.group(:structure_id).count
    recettes = hub.revenues.group(:structure_id).count
    {
      structures: hub.structures.ordered.map { |s| structure(s, depenses[s.id].to_i, recettes[s.id].to_i) },
      regimes: Structure::VAT_REGIMES.map { |r| { cle: r, libelle: I18n.t("administratio.structures.regime.#{r}") } },
      liens: { messages_factures: CHEMINS.administratio_invoice_emails_path }
    }
  end

  def structure(s, depenses, recettes)
    {
      id: s.id, name: s.name, default: s.default?, enterprise_number: s.enterprise_number,
      vat_regime: { cle: s.vat_regime, libelle: I18n.t("administratio.structures.regime.#{s.vat_regime}") },
      address: s.address, email: s.email, phone: s.phone, iban: s.iban, website: s.website, terms_url: s.terms_url,
      next_invoice_number: s.next_invoice_number, recommand_company_id: s.recommand_company_id,
      depenses: depenses, recettes: recettes,
      manquant: s.missing_for_quoting.map { |champ| QUOTING.fetch(champ, champ.to_s) },
      # Le modèle refuse la suppression tant qu'une pièce, une facture, un
      # compte ou une déclaration y est rattaché : l'écran ne l'offre pas.
      supprimable: %i[expenses revenues sales_invoices cash_accounts vat_declarations].none? { |a| s.public_send(a).exists? }
    }
  end

  # ── Catégories ─────────────────────────────────────────────────────────────

  def categories(hub)
    toutes = hub.finance_categories.ordered.to_a
    usage = FinanceCategory.usage_for(hub)
    actives, archivees = toutes.partition(&:enabled?)
    connus = toutes.map { |c| c.label.downcase }
    hors_liste = usage.reject { |cle, _| connus.include?(cle) }.values.sort_by { |u| -(u[:expenses] + u[:revenues]) }
    {
      actives: actives.each_with_index.map { |c, i| categorie(c, usage, premier: i.zero?, dernier: i == actives.size - 1) },
      archivees: archivees.each_with_index.map { |c, i| categorie(c, usage, premier: i.zero?, dernier: i == archivees.size - 1) },
      hors_liste: hors_liste.map do |u|
        cote = if u[:expenses].positive? && u[:revenues].positive? then "both" elsif u[:expenses].positive? then "expense" else "revenue" end
        { libelle: u[:label], depenses: u[:expenses], recettes: u[:revenues], cote: cote }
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
  def message_categorie(outcome, cle, **opts)
    phrases = [ I18n.t("administratio.finance_categories.flash.#{cle}", **opts) ]
    phrases << I18n.t("administratio.finance_categories.flash.moved", count: outcome.moved) if outcome.moved.positive?
    phrases << I18n.t("administratio.finance_categories.flash.kept", count: outcome.kept) if outcome.kept.positive?
    phrases.join(" ")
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
    ecart = i.balance_gap_cents
    etat = if ecart.nil? then "inconnu" elsif ecart.zero? then "ok" else "ecart" end
    { etat: etat, ecart_cents: ecart&.abs, grand_livre_cents: i.ledger_balance_cents }
  end

  def fiche_import(i)
    compte = i.cash_account
    mouvements = compte.transactions.where(coda_import_id: i.id).or(compte.transactions.where(id: i.adopted_transaction_ids)).order(:date, :id)
    ligne_import(i).merge(
      soldes: { ancien_le: i.old_balance_on, ancien_cents: i.old_balance_cents, nouveau_le: i.new_balance_on, nouveau_cents: i.new_balance_cents },
      cree: i.created_count,
      bloquants: i.undone? ? 0 : i.blocking_transactions.count,
      fichier_url: i.file.attached? ? CHEMINS.rails_blob_path(i.file, disposition: "attachment", only_path: true) : nil,
      mouvements: mouvements.map do |tx|
        { id: tx.id, date: tx.date, montant_cents: tx.amount_cents, contrepartie: tx.counterpart.presence, memo: tx.memo.presence,
          cree: tx.coda_import_id == i.id, rapproche: tx.reconciled_document_id.present?, ecarte: tx.status == "ignored",
          url: format(PIECES["Transaction"][1], tx.id) }
      end
    )
  end

  def apercu(plan, compte)
    st = plan.statement
    {
      compte: { id: compte.id, nom: compte.name },
      iban: st.iban.presence,
      iban_pose: compte.iban.blank? && st.iban.present?,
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

  def journal(hub, params)
    filtres = filtres_journal(params)
    scope = FinanceAuditEvent.where(hub_id: hub.id)
    scope = scope.where(auditable_type: filtres[:type]) if filtres[:type]
    scope = scope.where(action: filtres[:geste]) if filtres[:geste]
    scope = scope.where(created_at: filtres[:du].beginning_of_day..) if filtres[:du]
    scope = scope.where(created_at: ..filtres[:au].end_of_day) if filtres[:au]
    offset = [ params[:offset].to_i, 0 ].max
    total = scope.count
    events = scope.includes(:structure).order(sequence: :desc).offset(offset).limit(PAR_PAGE).to_a
    existants = existants(hub, events)
    rompue = FinanceAuditEvent.verify_chain(hub)
    {
      filtres: filtres.transform_values { |v| v&.to_s },
      options: {
        types: TYPES_PIECE.map { |cle, libelle| { cle: cle, libelle: libelle } },
        gestes: FinanceAuditEvent::ACTIONS.map { |a| { cle: a, libelle: I18n.t("finance_audit.actions.#{a}") } }
      },
      chaine: { intacte: rompue.nil?, premiere_rompue: rompue&.sequence },
      total: total,
      page: { offset: offset, par_page: PAR_PAGE, precedent: offset.positive? ? [ offset - PAR_PAGE, 0 ].max : nil,
              suivant: offset + PAR_PAGE < total ? offset + PAR_PAGE : nil },
      evenements: events.map { |ev| evenement(ev, existants) }
    }
  end

  def filtres_journal(params)
    jour = ->(v) { v.present? ? (Date.iso8601(v.to_s) rescue nil) : nil }
    { type: (params[:type] if TYPES_PIECE.key?(params[:type].to_s)),
      geste: (params[:geste] if FinanceAuditEvent::ACTIONS.include?(params[:geste].to_s)),
      du: jour.(params[:du]), au: jour.(params[:au]) }
  end

  # Les pièces encore là (une pièce supprimée garde ses lignes, sans lien).
  def existants(hub, events)
    events.group_by(&:auditable_type).to_h do |type, evs|
      assoc = PIECES.dig(type, 0)
      ids = assoc ? hub.public_send(assoc).where(id: evs.map(&:auditable_id).uniq).pluck(:id).to_set : Set.new
      [ type, ids ]
    end
  end

  def evenement(ev, existants)
    changements = ev.action == "created" ? [] : H.journal_changes(ev).reject { |libelle, _a, _b| libelle == H.journal_field_label("documents") }
    gabarit = PIECES.dig(ev.auditable_type, 1)
    present = existants.fetch(ev.auditable_type, Set.new).include?(ev.auditable_id)
    {
      id: ev.id, sequence: ev.sequence, action: ev.action, libelle: H.journal_action_label(ev),
      quand: ev.created_at.iso8601, qui: court(H.journal_actor(ev)), source: H.journal_source_label(ev),
      piece: { type: ev.auditable_type, type_libelle: TYPES_PIECE.fetch(ev.auditable_type, ev.auditable_type),
               reference: ev.piece_reference.presence && court(ev.piece_reference), id: ev.auditable_id,
               url: present && gabarit ? format(gabarit, ev.auditable_id) : nil },
      structure: ev.structure&.name,
      changements: changements.map { |libelle, avant, apres| { champ: court(libelle), avant: court(avant), apres: court(apres) } },
      motif: ev.reason.presence && court(ev.reason),
      documents: H.journal_documents(ev).map do |nom, blob|
        { nom: court(nom), url: blob && CHEMINS.rails_blob_path(blob, disposition: "inline", only_path: true) }
      end
    }
  end

  def court(texte) = texte.to_s.tr("—", "–")
end
