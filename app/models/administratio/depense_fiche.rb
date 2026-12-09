# v2 : la fiche d'une DÉPENSE, ouverte dans le tiroir de la liste React
# (v1 `administratio/expenses/_detail`) : le numéro, le statut, le fournisseur,
# les montants, les lignes multi-taux, les dates, la catégorie, les pôles, la
# structure, la ventilation, les justificatifs et les mouvements bancaires qui
# la soldent, et le journal de la pièce (v1 `administratio/_piece_journal`).
# `suppression` dit si la pièce se supprime et à quelle condition (motif exigé
# pour une pièce numérotée, refus si elle est rapprochée ou dans un exercice
# clôturé), comme la fiche v1.
class Administratio::DepenseFiche
  CHEMINS = Rails.application.routes.url_helpers
  H = ApplicationController.helpers

  def initialize(expense)
    @e = expense
  end

  def as_json(*)
    e = @e
    qui = e.supplier.presence || e.supplier_contact&.display_name
    mouvements = e.reconciled_transactions.includes(:cash_account).order(:date, :id).to_a
    rapproche = mouvements.sum { |tx| tx.amount_cents.abs }
    {
      id: e.id,
      numero: e.numbered? ? e.piece_reference : nil,
      statut: { cle: e.status, libelle: H.expense_status_badge(e.status).last },
      fournisseur: qui && {
        nom: qui,
        url: e.supplier_contact ? CHEMINS.administratio_fournisseur_path(e.supplier_contact) : CHEMINS.par_nom_administratio_fournisseurs_path(nom: qui.squish)
      },
      especes: e.cash?,
      libelle: e.name.presence,
      ttc_cents: e.total_incl_vat_cents.to_i,
      ht_cents: e.amount_excl_vat_cents.to_i,
      tva_cents: e.vat_cents.to_i,
      taux: H.vat_rate_cell(e),
      lignes: e.multi_rate? ? e.lines.map { |l| { libelle: l.label.presence, taux: H.vat_rate_label(l.vat_rate), ht_cents: l.amount_excl_vat_cents.to_i } } : [],
      date_facture: e.invoice_date&.iso8601,
      date_paiement: e.payment_date&.iso8601,
      categorie: e.category.presence,
      poles: e.poles.sort_by(&:position).map { |p| { id: p.id, nom: p.label, couleur: H.pole_color_of(p) } },
      structure: e.structure && e.hub.structures.many? ? e.structure.name : nil,
      ventilation: e.allocations.includes(:project).map { |a| { projet: a.project&.name, montant_cents: a.amount_cents.to_i } },
      justificatifs: e.documents.attachments.map do |a|
        { id: a.id, nom: a.filename.to_s, type: a.content_type.to_s, url: CHEMINS.rails_blob_path(a, disposition: "inline", only_path: true) }
      end,
      justificatif_requis: e.justificatif_requis?,
      mouvements: mouvements.map do |tx|
        { id: tx.id, date: tx.date&.iso8601, compte: tx.cash_account&.name, libelle: tx.memo.presence || tx.counterpart.presence,
          montant_cents: tx.amount_cents.to_i, url: CHEMINS.edit_administratio_transaction_path(tx) }
      end,
      soldee: mouvements.any? && rapproche == e.total_incl_vat_cents.to_i.abs,
      comptes: mouvements.filter_map(&:cash_account).uniq.sort_by(&:id).map { |c| Administratio::DepensesVue.compte(c) },
      verrouillee: e.fiscal_locked?,
      suppression: {
        possible: mouvements.empty? && !e.fiscal_locked?,
        motif_requis: e.deletion_reason_required?,
        refus: (if mouvements.any? then "rapprochee"
                elsif e.fiscal_locked? then "exercice_cloture"
                end)
      },
      journal: journal,
      liens: {
        page: CHEMINS.administratio_expense_path(e),
        modifier: CHEMINS.edit_administratio_expense_path(e),
        dupliquer: CHEMINS.new_administratio_expense_path(dupliquer: e.id)
      }
    }
  end

  private

  def journal = Administratio::JournalDePiece.lignes(@e)
end
