require "base64"

# Administratio — une facture de vente traduite pour l'API Recommand.eu (2026-10-27,
# phase 2 Billit → Recommand). Recommand prend du JSON et écrit lui-même l'UBL
# Peppol BIS 3 : on lui donne nos montants TELS QU'ILS SONT sur le PDF (totaux et
# ventilation TVA explicites), et le PDF lui-même en pièce jointe, pour que le
# client reçoive exactement le document émis.
#
# Pas de vendeur dans le corps : Recommand le remplit depuis l'entreprise
# enregistrée chez lui (identifiants vérifiés, toujours d'accord avec Peppol).
class SalesInvoicePeppol
  require "bigdecimal"
  require "bigdecimal/util"

  # Les schémas d'adresse Peppol par pays : le numéro d'entreprise en Belgique,
  # le numéro de TVA ailleurs (un client hors de ces pays reçoit un email).
  VAT_SCHEMES = { "NL" => "9944", "FR" => "9957", "LU" => "9938", "DE" => "9930" }.freeze

  # Adresse Peppol d'un client d'après son numéro de TVA (« BE 0123.456.749 »,
  # « 0123456749 » pour un client belge) — nil quand on ne sait pas la former.
  def self.address_for(vat_number, country = "BE")
    raw = vat_number.to_s.gsub(/[\s.\-]/, "").upcase
    return nil if raw.blank?
    prefix = raw[/\A[A-Z]{2}/] || country.to_s.upcase
    digits = raw.delete_prefix(prefix)
    if prefix == "BE"
      digits = digits.gsub(/\D/, "")
      digits = "0#{digits}" if digits.size == 9
      digits.size == 10 ? "0208:#{digits}" : nil
    elsif (scheme = VAT_SCHEMES[prefix]) && digits.present?
      "#{scheme}:#{prefix}#{digits}"
    end
  end

  # Toutes les adresses sous lesquelles le client peut être inscrit, dans l'ordre
  # d'essai. En Belgique, `0208:` (n° d'entreprise) est l'adresse standard, mais
  # certains points d'accès n'inscrivent que `9925:BE…` (n° de TVA) : on essaie
  # les deux avant de passer à l'email.
  def self.addresses_for(vat_number, country = "BE")
    first = address_for(vat_number, country)
    return [] unless first
    return [ first ] unless first.start_with?("0208:")
    [ first, "9925:BE#{first.delete_prefix("0208:")}" ]
  end

  def initialize(invoice)
    @invoice = invoice
    @structure = invoice.structure
  end

  def document_type = @invoice.credit_note? ? "creditNote" : "invoice"

  def peppol_address = self.class.address_for(buyer[:vat_number], buyer[:country])
  def peppol_addresses = self.class.addresses_for(buyer[:vat_number], buyer[:country])

  def document
    doc = {
      (@invoice.credit_note? ? :creditNoteNumber : :invoiceNumber) => @invoice.reference,
      issueDate: @invoice.issue_date&.iso8601,
      currency: "EUR",
      buyerReference: @invoice.buyer_reference.presence || @invoice.reference,
      note: [ @invoice.title, @invoice.note.presence ].compact.join("\n"),
      buyer: buyer_party,
      lines: lines,
      totals: totals,
      vat: vat,
      attachments: [ pdf_attachment ]
    }
    unless @invoice.credit_note?
      doc[:paymentMeans] = [ { paymentMethod: "credit_transfer", iban: @structure.iban.to_s.gsub(/\s/, "").upcase,
                               reference: @invoice.structured_communication } ]
      doc[:dueDate] = @invoice.due_date&.iso8601
      doc[:paymentTerms] = { note: I18n.t("administratio.sales_invoices.delivery.payment_terms", days: payment_days) }
    end
    if @invoice.credit_note? && (credited = @invoice.credited_invoice)
      doc[:invoiceReferences] = [ { id: credited.reference, issueDate: credited.issue_date&.iso8601 } ]
    elsif !@invoice.credit_note? && (refs = @invoice.advance_invoice_references).any?
      doc[:invoiceReferences] = refs # 2026-12-01 : la facture d'acompte déduite
    end
    doc.compact
  end

  # L'email au client : objet et message du modèle de la structure ou du pôle
  # (`InvoiceEmailTemplate`, 2026-10-29), sinon le texte par défaut ; notre PDF joint.
  def email_options(to:)
    message = InvoiceEmailTemplate.render(@invoice)
    { to: Array(to), subject: message[:subject], htmlBody: message[:html] }
  end

  private

  def buyer = @buyer ||= @invoice.buyer

  def payment_days = @invoice.due_date && @invoice.issue_date ? (@invoice.due_date - @invoice.issue_date).to_i : SalesInvoice::PAYMENT_DAYS

  def kind_label = I18n.t(@invoice.credit_note? ? "administratio.sales_invoices.kind.credit_note" : "administratio.sales_invoices.kind.invoice")

  def buyer_party
    vat = buyer[:vat_number].to_s.gsub(/[\s.\-]/, "").upcase
    vat = "#{buyer[:country].presence || "BE"}#{vat}" if vat.present? && vat !~ /\A[A-Z]{2}/
    vat = "BE0#{vat[2..]}" if vat.match?(/\ABE\d{9}\z/)
    { name: buyer[:name], street: buyer[:street], postalZone: buyer[:postal_code], city: buyer[:city],
      country: buyer[:country].presence || "BE", vatNumber: vat.presence }.compact
  end

  # Un séparateur (`section`) ne voyage pas : Peppol ne connaît que des lignes
  # facturées, et le PDF joint montre les sections au client.
  #
  # 2026-12-01 : un acompte déduit voyage en QUANTITÉ NÉGATIVE, à prix positif
  # (BR-27 interdit un prix négatif) : quantité × prix = HT négatif de la ligne.
  def lines
    @invoice.ordered_lines.reject(&:section?).map do |line|
      cat = category(line.vat_rate)
      { name: line.description.to_s.truncate(200), quantity: decimal(line.sign * line.quantity.to_d, 3),
        netPriceAmount: price(line.net_unit_price), netAmount: money(line.net_cents),
        vat: { category: cat[:code], percentage: decimal(cat[:percent], 2) } }
    end
  end

  # La ventilation TVA, par catégorie et taux, avec le motif d'exonération que
  # Peppol exige pour E (exonéré) et AE (autoliquidation).
  def subtotals
    @subtotals ||= @invoice.vat_breakdown.group_by { |g| category(g[:rate]).values_at(:code, :percent) }.map do |(code, percent), groups|
      cat = category(groups.first[:rate])
      { taxableAmount: money(groups.sum { _1[:base_cents] }), vatAmount: money(groups.sum { _1[:vat_cents] }),
        category: code, percentage: decimal(percent, 2), exemptionReasonCode: cat[:reason_code],
        exemptionReason: cat[:reason] }.compact
    end
  end

  def vat = { totalVatAmount: money(@invoice.vat_cents), subtotals: subtotals }

  def totals
    { taxExclusiveAmount: money(@invoice.amount_excl_vat_cents), taxInclusiveAmount: money(@invoice.total_incl_vat_cents),
      payableAmount: money(@invoice.total_incl_vat_cents) }
  end

  def category(rate)
    t = ->(key) { I18n.t("administratio.sales_invoices.delivery.exemption.#{key}") }
    return { code: "E", percent: 0, reason: t.(:franchise) } if @structure.franchise?
    case rate.to_s
    when "intracom" then { code: "AE", percent: 0, reason_code: "VATEX-EU-AE", reason: t.(:intracom) }
    when "exempt" then { code: "E", percent: 0, reason: t.(:exempt) }
    else
      percent = rate.to_s.to_d
      percent.positive? ? { code: "S", percent: percent } : { code: "Z", percent: 0 }
    end
  end

  def pdf_attachment
    data = @invoice.pdf.attached? ? @invoice.pdf.download : SalesInvoicePdf.new(@invoice).render
    { id: @invoice.reference.to_s, filename: @invoice.pdf_filename, mimeCode: "application/pdf",
      description: @invoice.label, embeddedDocument: Base64.strict_encode64(data) }
  end

  def money(cents) = format("%.2f", cents.to_i / 100r)

  def decimal(value, places) = format("%.#{places}f", value.to_d)

  # Un prix unitaire : deux décimales au moins, jusqu'à six quand il vient d'un
  # TTC (49 € TVAC ×3 → HT 121,49 → 40.496667), pour que quantité × prix
  # retombe sur le HT de la ligne.
  def price(value) = format("%.6f", value.to_d).sub(/(\.\d\d\d*?)0+\z/, '\\1')
end
