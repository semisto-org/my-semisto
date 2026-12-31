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
    who = e.supplier.presence || e.supplier_contact&.display_name
    transactions = e.reconciled_transactions.includes(:cash_account).order(:date, :id).to_a
    reconciled = transactions.sum { |tx| tx.amount_cents.abs }
    {
      id: e.id,
      numero: e.numbered? ? e.piece_reference : nil,
      statut: { cle: e.status, libelle: H.expense_status_badge(e.status).last },
      fournisseur: who && {
        nom: who,
        url: Administratio::LiensReact.fournisseur(contact_id: e.supplier_contact&.id, name: who)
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
      mouvements: transactions.map do |tx|
        { id: tx.id, date: tx.date&.iso8601, compte: tx.cash_account&.name, libelle: tx.memo.presence || tx.counterpart.presence,
          montant_cents: tx.amount_cents.to_i, url: Administratio::LiensReact.mouvement(tx.id) }
      end,
      soldee: transactions.any? && reconciled == e.total_incl_vat_cents.to_i.abs,
      comptes: transactions.filter_map(&:cash_account).uniq.sort_by(&:id).map { |c| Administratio::DepensesVue.compte(c) },
      verrouillee: e.fiscal_locked?,
      suppression: {
        possible: transactions.empty? && !e.fiscal_locked?,
        motif_requis: e.deletion_reason_required?,
        refus: (if transactions.any? then "rapprochee"
                elsif e.fiscal_locked? then "exercice_cloture"
                end)
      },
      journal: journal,
      liens: {
        page: Administratio::LiensReact.depense(e.id),
        modifier: Administratio::LiensReact.depense_a_modifier(e.id),
        dupliquer: Administratio::LiensReact.depense_neuve(duplicate: e.id)
      }
    }
  end

  private

  def journal = Administratio::JournalDePiece.lignes(@e)
end
