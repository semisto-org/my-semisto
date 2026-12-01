# Factures d'achat Peppol (2026-10-21) — petits libellés de l'écran.
module AdministratioPeppolHelper
  # « 3 jours avant la facture », « le même jour », « 2 mois après la facture ».
  def peppol_ecart(date_piece, date_facture)
    return nil unless date_piece && date_facture

    jours = (date_facture - date_piece).to_i
    return t("administratio.peppol_invoices.ecart.meme_jour") if jours.zero?

    sens = jours.positive? ? "avant" : "apres"
    n = jours.abs
    if n < 45
      t("administratio.peppol_invoices.ecart.#{sens}", count: n)
    else
      t("administratio.peppol_invoices.ecart.mois_#{sens}", count: (n / 30.4).round)
    end
  end

  # « 21 % », « 6 % » — le libellé d'un groupe de TVA Billit.
  def peppol_taux(rate) = "#{rate.to_s.tr(".", ",")} %"
end
