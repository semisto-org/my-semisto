# v2 : la fiche d'une RECETTE, ouverte dans le tiroir de la liste React
# (v1 `administratio/revenues/_detail`) : le numéro, le statut, le client, les
# montants et la contribution au fonctionnement, sa facture de vente (la voir
# avec son envoi Peppol ou email, ou l'émettre), l'import Peppol, les lignes
# multi-taux, les dates, la catégorie, le pôle, la structure, la ventilation,
# les justificatifs (une recette d'origine interne n'en attend pas), les
# mouvements qui la soldent, le journal et la suppression, comme la fiche v1.
class Administratio::RevenueRecord
  PATHS = Rails.application.routes.url_helpers
  H = ApplicationController.helpers
  SENDING = "administratio.sales_invoices.delivery".freeze

  def initialize(revenue)
    @r = revenue
  end

  def as_json(*)
    r = @r
    transactions = r.reconciled_transactions.includes(:cash_account).order(:date, :id).to_a
    reconciled = transactions.sum { |tx| tx.amount_cents.abs }
    invoice = r.sales_invoices.max_by(&:id)
    {
      id: r.id,
      numero: r.numbered? ? r.piece_reference : nil,
      statut: { cle: r.status, libelle: H.revenue_status_badge(r.status).last },
      client: Administratio::RevenuesView.client(r),
      especes: r.cash?,
      libelle: r.name.presence,
      ttc_cents: r.total_incl_vat_cents.to_i,
      ht_cents: r.amount_excl_vat_cents.to_i,
      tva_cents: r.vat_cents.to_i,
      taux: H.vat_rate_cell(r),
      contribution_cents: r.contribution_cents.to_i.positive? ? r.contribution_cents.to_i : nil,
      facture: invoice && {
        libelle: invoice.label,
        url: "/app/administration/invoices?record=#{invoice.id}",
        avoir: invoice.credit_note?,
        envoi: envoi(invoice)
      },
      # Une recette sans facture l'émet depuis ses montants (v1 « Émettre une facture »).
      emettre_facture: invoice ? nil : "/app/administration/invoices?record=new&revenue=#{r.id}",
      # Une facture de vente reprise de Peppol (Billit) : ses montants font foi.
      peppol: r.billit_order_id.present?,
      lignes: r.multi_rate? ? r.lines.map { |l| { libelle: l.label.presence, taux: H.vat_rate_label(l.vat_rate), ht_cents: l.amount_excl_vat_cents.to_i } } : [],
      date: r.date&.iso8601,
      date_encaissement: r.received_at&.iso8601,
      mode_encaissement: I18n.t("administratio.revenues.payment_label.#{r.payment_method}", default: r.payment_method.to_s),
      categorie: r.category.presence,
      rubrique: r.legal_rubric.present? ? I18n.t("administratio.fiscal_years.pdf.rubrics.#{r.legal_rubric}") : nil,
      pole: Administratio::RevenuesView.pole(r),
      structure: r.structure && r.hub.structures.many? ? r.structure.name : nil,
      inscriptions: r.registration_income? ? true : false,
      ventilation: r.allocations.includes(:project).map { |a| { projet: a.project&.name, montant_cents: a.amount_cents.to_i } },
      justificatifs: r.documents.attachments.map do |a|
        { id: a.id, nom: a.filename.to_s, type: a.content_type.to_s, url: PATHS.rails_blob_path(a, disposition: "inline", only_path: true) }
      end,
      justificatif_requis: r.justificatif_requis?,
      origine_interne: r.origine_interne.present? ? I18n.t("administratio.liste.justificatif.interne_titre.#{r.origine_interne}") : nil,
      mouvements: transactions.map do |tx|
        { id: tx.id, date: tx.date&.iso8601, compte: tx.cash_account&.name, libelle: tx.memo.presence || tx.counterpart.presence,
          montant_cents: tx.amount_cents.to_i, url: Administratio::ReactLinks.mouvement(tx.id) }
      end,
      soldee: transactions.any? && reconciled == r.total_incl_vat_cents.to_i.abs,
      comptes: transactions.filter_map(&:cash_account).uniq.sort_by(&:id).map { |c| Administratio::ExpensesView.compte(c) },
      verrouillee: r.fiscal_locked?,
      suppression: {
        possible: transactions.empty? && !r.fiscal_locked? && invoice.nil?,
        motif_requis: r.deletion_reason_required?,
        refus: (if transactions.any? then "rapprochee"
                elsif r.fiscal_locked? then "exercice_cloture"
                elsif invoice then "facturee"
                end)
      },
      journal: Administratio::RecordJournal.lignes(r),
      liens: {
        page: Administratio::ReactLinks.recette(r.id),
        # v1 : une recette facturée se duplique par sa facture (brouillon neuf).
        dupliquer_facture: invoice && !invoice.credit_note? ? "/app/administration/invoices?record=new&duplicate=#{invoice.id}" : nil
      }
    }
  end

  private

  # L'envoi de la facture au client (Peppol, email, ou noté à la main) et ce
  # que la livraison en dit.
  def envoi(invoice)
    return nil unless invoice.sent_at
    channel = invoice.delivery_channel.presence
    {
      canal: channel && I18n.t("#{SENDING}.channels.#{channel}", default: channel),
      statut: invoice.delivery_status.presence && {
        cle: invoice.delivery_status, libelle: I18n.t("#{SENDING}.statuses.#{invoice.delivery_status}", default: invoice.delivery_status)
      }
    }
  end
end
