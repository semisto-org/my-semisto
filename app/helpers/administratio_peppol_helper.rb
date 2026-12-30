# Factures d'achat Peppol (2026-10-21) — petits libellés de l'écran.
module AdministratioPeppolHelper
  # « 3 jours avant la facture », « le même jour », « 2 mois après la facture ».
  def peppol_ecart(record_date, invoice_date)
    return nil unless record_date && invoice_date

    days = (invoice_date - record_date).to_i
    return t("administratio.peppol_invoices.ecart.meme_jour") if days.zero?

    direction = days.positive? ? "avant" : "apres"
    n = days.abs
    if n < 45
      t("administratio.peppol_invoices.ecart.#{direction}", count: n)
    else
      t("administratio.peppol_invoices.ecart.mois_#{direction}", count: (n / 30.4).round)
    end
  end

  # « 21 % », « 6 % » — le libellé d'un groupe de TVA Billit.
  def peppol_taux(rate) = "#{rate.to_s.tr(".", ",")} %"
end
