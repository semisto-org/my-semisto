# v2 : le formulaire d'une RECETTE dans le tiroir (v1 `administratio/revenues/_form`),
# et les listes que les cellules éditables proposent (statuts, taux, pôles,
# modes d'encaissement) ; clients et projets se cherchent (`SearchedChoices`).
#
# `field_values` est la pièce telle que le formulaire l'ouvre : la pièce elle-même
# (Modifier), sa copie (Dupliquer, `DuplicableRecord#duplicata` : montants vides,
# date du jour, brouillon) ou une pièce neuve (Nouvelle recette, mêmes défauts
# qu'en v1 : date du jour, brouillon, taux 0).
class Administratio::RevenueForm
  H = ApplicationController.helpers
  D = Administratio::ExpensesView

  # `transaction` : « Créer la recette depuis ce mouvement » (Rapprochement, v1
  # `revenues#new?from_transaction=`) : une pièce neuve préremplie du mouvement.
  def initialize(hub:, revenue: nil, source: nil, transaction: nil)
    @hub = hub
    @source = source
    @revenue = revenue || source&.duplicata || hub.revenues.new(date: Date.current, status: "draft", vat_rate: "0")
    @persisted = revenue.present?
    since(transaction) if transaction && !@persisted && source.nil?
  end

  def as_json(*)
    { field_values: field_values, options: self.class.options(@hub, @revenue) }
  end

  def self.options(hub, revenue = hub.revenues.new)
    {
      structures: hub.structures.ordered.map { |s| { key: s.id.to_s, label: s.name } },
      statuses: Revenue::STATUSES.map { |s| { key: s, label: I18n.t("administratio.revenues.status_label.#{s}") } },
      rate: H.vat_rate_options_for(revenue).map { |label, key| { key: key.to_s, label: label } },
      sections: Revenue::LEGAL_RUBRICS.map { |r| { key: r, label: I18n.t("administratio.fiscal_years.pdf.rubrics.#{r}") } },
      collections: Revenue::PAYMENT_METHODS.map { |p| { key: p, label: I18n.t("administratio.revenues.payment_label.#{p}") } },
      categories: FinanceCategory.labels_for(hub, "revenue"),
      poles: hub.poles.where(enabled: true).order(:position).map { |p| { key: p.id.to_s, label: p.label, color: H.pole_color_of(p) } }
    }
  end

  private

  # Le TTC du relevé est saisi TVA comprise : il reste exact au cent (comme la v1).
  def since(tx)
    @revenue.assign_attributes(
      name: tx.memo.presence || tx.counterpart.presence || "",
      status: "received", payment_method: "bank_transfer",
      date: tx.date, received_at: tx.date, vat_rate: @hub.default_vat_rate,
      vat_included: true, total_incl_vat_cents: tx.amount_cents.abs
    )
  end

  def field_values
    r = @revenue
    {
      id: (@persisted ? r.id : nil),
      name: r.name.to_s,
      structure_id: (r.structure_id || Structure.default_for(@hub)&.id).to_s,
      status: r.status.to_s,
      contact_id: r.contact_id.to_s,
      # Le nom du client choisi : la liste des contacts se cherche (`/my/administration/contacts`).
      contact: r.contact&.display_name,
      category: r.category.to_s,
      # Vide sur une recette neuve : la rubrique suit alors la catégorie (v1).
      legal_rubric: (@persisted || @source ? r.legal_rubric.to_s : ""),
      vat_included: r.vat_included? ? true : false,
      amount_euros: D.input(r.vat_included? ? r.total_incl_vat_cents : r.amount_excl_vat_cents),
      vat_rate: r.vat_rate.to_s,
      pole_id: r.pole_id.to_s,
      contribution_euros: r.contribution_cents.to_i.positive? ? D.input(r.contribution_cents) : "",
      registration_income: r.registration_income? ? true : false,
      payment_method: r.payment_method.to_s,
      date: r.date&.iso8601,
      received_at: r.received_at&.iso8601,
      notes: r.notes.to_plain_text.to_s,
      notes_html: RichBodyWithAttachments.source_html(r.notes),
      # Faux : des notes que l'éditeur ne sait pas garder (vidéo, cadre intégré) ; l'écran les laisse telles quelles.
      notes_editable: RichEditor.readable_back_with_attachments?(r.notes),
      lines: r.lines.map { |l| { id: l.id, label: l.label.to_s, amount_euros: D.input(l.amount_excl_vat_cents), vat_rate: l.vat_rate.to_s } },
      allocations: r.allocations.map { |a| { id: a.id, project_id: a.project_id.to_s, project: a.project&.name, amount_euros: D.input(a.amount_cents), note: a.note.to_s } },
      receipts: @persisted ? r.documents.attachments.map { |a| { id: a.id, name: a.filename.to_s } } : [],
      locked: @persisted && r.fiscal_locked?,
      peppol: @persisted && r.billit_order_id.present?
    }
  end
end
