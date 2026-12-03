# v2 : la fiche d'une VENTE du comptoir, ouverte dans le tiroir de la liste
# React, telle que la fiche v1 (`administratio/sales/_fiche`) la montre : les
# articles et la ventilation TVA par taux, les infos, l'acheteur, les recettes
# générées (rapprochées ou non) ; et pour Modifier, les valeurs du formulaire
# de correction. Exercice clôturé : la fiche le dit et ne se corrige plus.
class Administratio::VenteFiche
  attr_reader :sale

  def initialize(sale)
    @sale = sale
  end

  def as_json(*)
    verrou = sale.closed_fiscal_year
    revenues = sale.revenues.includes(:reconciled_transactions).order(:id).to_a
    {
      id: sale.id,
      date: sale.sold_at&.iso8601,
      articles: sale.summary,
      paiement: { cle: sale.payment_method, libelle: I18n.t("administratio.sales.payment_label.#{sale.payment_method}", default: sale.payment_method.to_s) },
      acheteur: Administratio::VentesVue.acheteur(sale),
      note: sale.note.presence,
      total_cents: sale.total_cents.to_i,
      lignes: sale.items.map do |i|
        { id: i.id, produit: i.product_name, prix_cents: i.unit_price_cents.to_i, quantite: i.quantity.to_i,
          taux: H.vat_rate_label(i.vat_rate), total_cents: i.total_cents.to_i }
      end,
      ventilation: sale.vat_breakdown.sort_by { |rate, _| rate.to_f }.map do |rate, m|
        { taux: H.vat_rate_label(rate), ht_cents: m[:ht], tva_cents: m[:tva], ttc_cents: m[:ttc] }
      end,
      recettes: revenues.map do |r|
        { id: r.id, numero: r.piece_reference, taux: H.vat_rate_label(r.vat_rate), total_cents: r.total_incl_vat_cents.to_i,
          rapprochee: r.reconciled_transactions.any? }
      end,
      exercice_cloture: Administratio::VentesVue.message_verrou(verrou),
      rapprochee: revenues.any? { |r| r.reconciled_transactions.any? },
      # Supprimer (v1 `destroy`) : refusé dans un exercice clôturé, ou quand une
      # recette est rapprochée (elle refuserait de partir).
      suppression: {
        possible: verrou.nil? && revenues.none? { |r| r.reconciled_transactions.any? },
        motif_requis: false,
        refus: (if verrou then "exercice_cloture" elsif revenues.any? { |r| r.reconciled_transactions.any? } then "rapprochee" end)
      },
      formulaire: formulaire
    }
  end

  private

  # Les valeurs que le formulaire de correction rouvre (v1 `sale_update_params`).
  def formulaire
    {
      sold_at: sale.sold_at&.iso8601,
      payment_method: sale.payment_method.to_s,
      contact_id: sale.contact_id&.to_s,
      contact: sale.contact&.display_name,
      customer_label: sale.customer_label.to_s,
      note: sale.note.to_s,
      lignes: sale.items.map do |i|
        { id: i.id, shop_product_id: i.shop_product_id&.to_s, product_name: i.product_name.to_s,
          unit_price_euros: Administratio::DepensesVue.saisie(i.unit_price_cents.to_i), quantity: i.quantity.to_i.to_s, vat_rate: i.vat_rate.to_s }
      end
    }
  end

  H = ApplicationController.helpers
end
