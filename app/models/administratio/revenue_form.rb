# v2 : le formulaire d'une RECETTE dans le tiroir (v1 `administratio/revenues/_form`),
# et les listes que les cellules éditables proposent (statuts, taux, pôles,
# modes d'encaissement) ; clients et projets se cherchent (`SearchedChoices`).
#
# `valeurs` est la pièce telle que le formulaire l'ouvre : la pièce elle-même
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
    depuis(transaction) if transaction && !@persisted && source.nil?
  end

  def as_json(*)
    { valeurs: valeurs, options: self.class.options(@hub, @revenue) }
  end

  def self.options(hub, revenue = hub.revenues.new)
    {
      structures: hub.structures.ordered.map { |s| { cle: s.id.to_s, libelle: s.name } },
      statuts: Revenue::STATUSES.map { |s| { cle: s, libelle: I18n.t("administratio.revenues.status_label.#{s}") } },
      taux: H.vat_rate_options_for(revenue).map { |label, key| { cle: key.to_s, libelle: label } },
      rubriques: Revenue::LEGAL_RUBRICS.map { |r| { cle: r, libelle: I18n.t("administratio.fiscal_years.pdf.rubrics.#{r}") } },
      encaissements: Revenue::PAYMENT_METHODS.map { |p| { cle: p, libelle: I18n.t("administratio.revenues.payment_label.#{p}") } },
      categories: FinanceCategory.labels_for(hub, "revenue"),
      poles: hub.poles.where(enabled: true).order(:position).map { |p| { cle: p.id.to_s, libelle: p.label, couleur: H.pole_color_of(p) } }
    }
  end

  private

  # Le TTC du relevé est saisi TVA comprise : il reste exact au cent (comme la v1).
  def depuis(tx)
    @revenue.assign_attributes(
      name: tx.memo.presence || tx.counterpart.presence || "",
      status: "received", payment_method: "bank_transfer",
      date: tx.date, received_at: tx.date, vat_rate: @hub.default_vat_rate,
      vat_included: true, total_incl_vat_cents: tx.amount_cents.abs
    )
  end

  def valeurs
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
      amount_euros: D.saisie(r.vat_included? ? r.total_incl_vat_cents : r.amount_excl_vat_cents),
      vat_rate: r.vat_rate.to_s,
      pole_id: r.pole_id.to_s,
      contribution_euros: r.contribution_cents.to_i.positive? ? D.saisie(r.contribution_cents) : "",
      registration_income: r.registration_income? ? true : false,
      payment_method: r.payment_method.to_s,
      date: r.date&.iso8601,
      received_at: r.received_at&.iso8601,
      notes: r.notes.to_plain_text.to_s,
      notes_html: RichBodyWithAttachments.source_html(r.notes),
      # Faux : des notes que l'éditeur ne sait pas garder (vidéo, cadre intégré) ; l'écran les laisse telles quelles.
      notes_editable: RichEditor.readable_back_with_attachments?(r.notes),
      lines: r.lines.map { |l| { id: l.id, label: l.label.to_s, amount_euros: D.saisie(l.amount_excl_vat_cents), vat_rate: l.vat_rate.to_s } },
      allocations: r.allocations.map { |a| { id: a.id, project_id: a.project_id.to_s, projet: a.project&.name, amount_euros: D.saisie(a.amount_cents), note: a.note.to_s } },
      justificatifs: @persisted ? r.documents.attachments.map { |a| { id: a.id, nom: a.filename.to_s } } : [],
      verrouillee: @persisted && r.fiscal_locked?,
      peppol: @persisted && r.billit_order_id.present?
    }
  end
end
