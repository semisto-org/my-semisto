# v2 : le formulaire d'une DÉPENSE dans le tiroir (v1 `administratio/expenses/_form`),
# et les listes que les cellules éditables proposent (statuts, taux, pôles,
# types de paiement) ; fournisseurs et projets se cherchent (`SearchedChoices`).
#
# `valeurs` est la pièce telle que le formulaire l'ouvre : la pièce elle-même
# (Modifier), sa copie (Dupliquer, `DuplicableRecord#duplicata` : montants vides,
# date du jour) ou une pièce neuve (Nouvelle dépense, mêmes défauts qu'en v1).
class Administratio::ExpenseForm
  H = ApplicationController.helpers

  # `transaction` : « Créer la dépense depuis ce mouvement » (Rapprochement, v1
  # `expenses#new?from_transaction=`) : une pièce neuve préremplie du mouvement.
  def initialize(hub:, expense: nil, source: nil, transaction: nil)
    @hub = hub
    @expense = expense || source&.duplicata ||
               hub.expenses.new(invoice_date: Date.current, status: "processing", vat_rate: hub.default_vat_rate)
    @persisted = expense.present?
    depuis(transaction) if transaction && !@persisted && source.nil?
  end

  def as_json(*)
    { valeurs: valeurs, options: self.class.options(@hub, @expense) }
  end

  def self.options(hub, expense = hub.expenses.new)
    {
      structures: hub.structures.ordered.map { |s| { cle: s.id.to_s, libelle: s.name } },
      statuts: Expense::STATUSES.map { |s| { cle: s, libelle: I18n.t("administratio.expenses.status_label.#{s}") } },
      taux: H.vat_rate_options_for(expense).map { |label, key| { cle: key.to_s, libelle: label } },
      zones: Expense::BILLING_ZONES.map { |z| { cle: z, libelle: I18n.t("administratio.expenses.zone_label.#{z}") } },
      taux_autoliquidation: [ { cle: "", libelle: I18n.t("administratio.expenses.none") } ] + hub.vat_rates.map { |r| { cle: r.to_s, libelle: "#{r} %" } },
      natures: Expense::SUPPLY_NATURES.map { |n| { cle: n, libelle: I18n.t("administratio.expenses.supply_nature_label.#{n}") } },
      types: Expense::EXPENSE_TYPES.map { |t| { cle: t, libelle: I18n.t("administratio.expenses.type_label.#{t}") } },
      paiements: Expense::PAYMENT_TYPES.map { |p| { cle: p, libelle: I18n.t("administratio.expenses.payment_label.#{p}") } },
      categories: FinanceCategory.labels_for(hub, "expense"),
      poles: hub.poles.where(enabled: true).order(:position).map { |p| { cle: p.id.to_s, libelle: p.label, couleur: H.pole_color_of(p) } }
    }
  end

  private

  # Les libellés et dates du mouvement ; son TTC est saisi TVA comprise, au taux
  # par défaut du hub (ajustable dans le formulaire) : la TVA s'en déduit et le
  # TTC reste celui du relevé au cent près (comme la v1).
  def depuis(tx)
    @expense.assign_attributes(
      name: tx.memo.presence || tx.counterpart.presence || "",
      supplier: tx.counterpart.to_s, status: "paid", payment_type: "bank_transfer",
      invoice_date: tx.date, payment_date: tx.date, vat_rate: @hub.default_vat_rate,
      vat_included: true, total_incl_vat_cents: tx.amount_cents.abs
    )
  end

  def valeurs
    e = @expense
    {
      id: (@persisted ? e.id : nil),
      name: e.name.to_s,
      structure_id: (e.structure_id || Structure.default_for(@hub)&.id).to_s,
      status: e.status.to_s,
      supplier: e.supplier.to_s,
      supplier_contact_id: e.supplier_contact_id.to_s,
      # Le nom du contact choisi : la liste des contacts se cherche (`/my/administration/contacts`).
      supplier_contact: e.supplier_contact&.display_name,
      vat_included: e.vat_included? ? true : false,
      amount_euros: saisie(e.vat_included? ? e.total_incl_vat_cents : e.amount_excl_vat_cents),
      vat_rate: e.vat_rate.to_s,
      billing_zone: e.billing_zone.to_s,
      eu_vat_rate: e.eu_vat_rate.to_s,
      supply_nature: e.supply_nature.to_s,
      expense_type: e.expense_type.to_s,
      category: e.category.to_s,
      pole_ids: e.poles.map { |p| p.id.to_s },
      payment_type: e.payment_type.to_s,
      invoice_date: e.invoice_date&.iso8601,
      payment_date: e.payment_date&.iso8601,
      reimbursed: e.reimbursed ? true : false,
      notes: e.notes.to_plain_text.to_s,
      notes_html: RichBodyWithAttachments.source_html(e.notes),
      # Faux : des notes que l'éditeur ne sait pas garder (vidéo, cadre intégré) ; l'écran les laisse telles quelles.
      notes_editable: RichEditor.readable_back_with_attachments?(e.notes),
      lines: e.lines.map { |l| { id: l.id, label: l.label.to_s, amount_euros: saisie(l.amount_excl_vat_cents), vat_rate: l.vat_rate.to_s } },
      allocations: e.allocations.map { |a| { id: a.id, project_id: a.project_id.to_s, projet: a.project&.name, amount_euros: saisie(a.amount_cents), note: a.note.to_s,
                                                 budget_line_id: a.budget_line_id, budget_line_settled: a.budget_line_settled } },
      justificatifs: @persisted ? e.documents.attachments.map { |a| { id: a.id, nom: a.filename.to_s } } : [],
      verrouillee: @persisted && e.fiscal_locked?
    }
  end

  # Un montant tel qu'on le retape (« 1234,50 »), vide s'il n'y en a pas.
  def saisie(cents) = cents.nil? ? "" : format("%.2f", cents / 100.0).tr(".", ",")
end
