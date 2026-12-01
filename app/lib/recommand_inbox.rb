# 2026-10-29 — phase 3 de Billit → Recommand.eu : les factures d'ACHAT reçues par
# Peppol arrivent dans la boîte de réception Recommand, et de là dans la file
# « Factures Peppol » d'Administratif, exactement comme celles de Billit : même
# table (`BillitInvoice`, direction `cost`), mêmes gestes (créer la dépense, la
# rattacher à une dépense existante, l'écarter).
#
# La boîte ne liste que les documents NON LUS : chacun est lu en détail
# (`parsed`, le document déjà décodé par Recommand), posé dans la file avec son
# PDF, puis marqué comme lu. Idempotence en base : la clé est l'identifiant du
# document Recommand (« doc_… »), rangé dans `billit_order_id` sous l'index
# unique par hub ; un document déjà connu est seulement marqué comme lu.
#
# Une facture déjà dans la file (même fournisseur, même numéro, par exemple
# reçue jadis par Billit) n'est pas reposée.
module RecommandInbox
  DOCUMENT_TYPES = { "invoice" => "invoice", "creditNote" => "credit_note" }.freeze
  PREFIX = "doc_".freeze

  Report = Struct.new(:staged, :known, :skipped, :errors, keyword_init: true) do
    def to_s = "nouvelles=#{staged.size} connues=#{known} écartées=#{skipped.size} erreurs=#{errors.size}"
  end

  module_function

  # Les boîtes à relever : l'entreprise de la configuration (structure par
  # défaut du hub par défaut) et celles des structures qui ont la leur.
  def mailboxes
    boxes = {}
    if (hub = default_hub) && RecommandConfig.company_id.present?
      boxes[RecommandConfig.company_id] = hub
    end
    Structure.where.not(recommand_company_id: [ nil, "" ]).includes(:hub).find_each do |structure|
      boxes[structure.recommand_company_id] ||= structure.hub
    end
    boxes
  end

  def sync_all!(http: nil)
    mailboxes.map { |company_id, hub| sync!(hub: hub, client: RecommandClient.from_config(company_id: company_id, http: http)) }
  end

  def sync!(hub:, client:)
    report = Report.new(staged: [], known: 0, skipped: [], errors: [])
    client.inbox.each do |summary|
      id = summary["id"].to_s
      next if id.blank?

      if hub.billit_invoices.exists?(billit_order_id: id)
        report.known += 1
      else
        stage(hub, client, client.document(id), report)
      end
      client.mark_as_read(id)
    rescue RecommandClient::Error, ActiveRecord::RecordInvalid, ArgumentError => e
      report.errors << "#{id} : #{e.message}"
    end
    report
  end

  def stage(hub, client, document, report)
    kind = DOCUMENT_TYPES[document["type"].to_s]
    parsed = document["parsed"]
    unless kind && parsed.is_a?(Hash)
      report.skipped << "#{document["id"]} (#{document["type"]})"
      return
    end

    seller = parsed["seller"] || {}
    number = (parsed["invoiceNumber"] || parsed["creditNoteNumber"]).to_s.strip.presence
    vat = seller["vatNumber"].to_s.gsub(/[\s.]/, "").upcase.presence
    if number && duplicate?(hub, number, vat, seller["name"])
      report.skipped << "#{document["id"]} (déjà dans la file : #{seller["name"]} #{number})"
      return
    end

    sign = kind == "credit_note" ? -1 : 1
    totals = parsed["totals"] || {}
    groups = vat_groups(parsed, sign)
    excl = cents(totals["taxExclusiveAmount"]) || groups.sum { _1["excl_cents"] }.abs
    vat_total = cents(parsed.dig("vat", "totalVatAmount")) || groups.sum { _1["vat_cents"] }.abs
    incl = cents(totals["taxInclusiveAmount"]) || (excl + vat_total)
    payable = cents(totals["payableAmount"])

    invoice = hub.billit_invoices.create!(
      billit_order_id: document["id"], direction: "cost", kind: kind, peppol: true,
      order_number: number, counterparty: seller["name"].to_s.strip.presence,
      counterparty_vat: vat, counterparty_email: seller["email"].to_s.strip.presence,
      counterparty_country: seller["country"].to_s.upcase.presence,
      title: parsed["note"].to_s.lines.first.to_s.strip.truncate(250).presence,
      order_date: date(parsed["issueDate"]) || date(document["createdAt"]),
      payment_reference: Array(parsed["paymentMeans"]).filter_map { _1["reference"].presence if _1.is_a?(Hash) }.first,
      paid: !payable.nil? && payable.zero? && incl.positive?,
      vat_groups: groups,
      amount_excl_vat_cents: sign * excl.abs, vat_cents: sign * vat_total.abs, total_incl_vat_cents: sign * incl.abs,
      vat_rate: dominant_rate(groups, hub)
    )
    attach_pdf!(invoice, client, document, parsed, number)
    report.staged << "#{invoice.name} #{invoice.total_incl_vat_cents / 100.0} €"
    invoice
  end

  # Même fournisseur (n° de TVA, à défaut nom) et même numéro : déjà dans la file.
  def duplicate?(hub, number, vat, name)
    scope = hub.billit_invoices.cost.where(order_number: number)
    return scope.where(counterparty_vat: vat).exists? if vat
    name.present? && scope.where("LOWER(counterparty) = ?", name.to_s.strip.downcase).exists?
  end

  def vat_groups(parsed, sign)
    Array(parsed.dig("vat", "subtotals")).filter_map do |s|
      next unless s.is_a?(Hash)
      excl = cents(s["taxableAmount"]).to_i.abs
      vat = cents(s["vatAmount"]).to_i.abs
      next if excl.zero? && vat.zero?
      { "rate" => rate_label(s["percentage"]), "excl_cents" => sign * excl, "vat_cents" => sign * vat }
    end.sort_by { -_1["rate"].to_f }
  end

  # Le taux qui porte le plus de base ; « exempt » sans TVA.
  def dominant_rate(groups, hub)
    return "exempt" if groups.sum { _1["vat_cents"] }.zero?
    rate = groups.max_by { _1["excl_cents"].abs }["rate"]
    rates = Array(hub.vat_rates).presence || Hub::DEFAULT_VAT_RATES
    rates.include?(rate) ? rate : rates.min_by { (_1.to_f - rate.to_f).abs }
  end

  # Le PDF du fournisseur s'il est joint ; sinon le rendu de Recommand.
  def attach_pdf!(invoice, client, document, parsed, number)
    pdf = Array(parsed["attachments"]).find { _1.is_a?(Hash) && _1["mimeCode"].to_s == "application/pdf" && _1["embeddedDocument"].present? }
    data = pdf ? Base64.decode64(pdf["embeddedDocument"]) : client.render_pdf(document["id"])
    return if data.blank?

    invoice.document.attach(io: StringIO.new(data), filename: "#{(number || document["id"]).to_s.parameterize}.pdf",
                            content_type: "application/pdf")
  rescue RecommandClient::Error, ArgumentError => e
    Rails.logger.warn("[recommand] PDF non attaché pour #{document["id"]} : #{e.message}")
  end

  # 21.00 → « 21 », 5.5 → « 5.5 », 0 → « 0 ».
  def rate_label(value)
    number = BigDecimal(value.to_s.presence || "0")
    number.frac.zero? ? number.to_i.to_s : number.to_s("F")
  rescue ArgumentError, TypeError
    "0"
  end

  # L'entreprise de la configuration appartient au premier hub (Semisto).
  def default_hub = Hub.order(:id).first

  # Recommand exprime les montants en euros décimaux (« 121.49 »).
  def cents(value)
    return nil if value.blank?
    (BigDecimal(value.to_s) * 100).round.to_i
  rescue ArgumentError
    nil
  end

  def date(value)
    Date.parse(value.to_s) if value.present?
  rescue Date::Error
    nil
  end
end
