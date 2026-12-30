# Administratio — l'ENVOI d'une facture émise au client, par Recommand.eu
# (2026-10-27, phase 2 Billit → Recommand ; Michael : « on saura envoyer des
# factures à des particuliers ? » — oui, par email).
#
# La route se décide au moment d'envoyer :
#   • client avec un numéro d'entreprise/TVA ET inscrit sur Peppol (en Belgique
#     sous `0208:` n° d'entreprise, sinon sous `9925:` n° de TVA) → Peppol, et
#     email de secours si Peppol échoue (quand la fiche a une adresse) ;
#   • entreprise absente de Peppol → email par Recommand à l'adresse de la
#     fiche, avec notre PDF ;
#   • particulier (fiche SANS numéro d'entreprise) → email envoyé directement
#     par My Semisto (`SalesInvoiceMailer`), sans Recommand (2026-11-03) :
#     Recommand exige l'adresse postale même pour un email, et un particulier
#     n'en a pas toujours. Ce canal-là ne demande donc ni clés Recommand ni
#     adresse, seulement un email.
# Recommand rend tout de suite un statut (`pending` le plus souvent) ; la suite
# (livrée, échec) se relit par `refresh!` — bouton de la fiche et passe horaire.
class SalesInvoiceDelivery
  class NotSendable < StandardError
    attr_reader :reasons

    def initialize(reasons)
      @reasons = Array(reasons)
      super(@reasons.to_sentence)
    end
  end

  # Statuts suivis jusqu'à confirmation : on cesse de relire après 30 jours.
  REFRESH_WINDOW = 30.days

  # Le transport HTTP (nil = Net::HTTP) ; les tests d'écran y posent un faux.
  class_attribute :default_http, instance_accessor: false

  def self.company_id_for(structure)
    return nil unless structure
    structure.recommand_company_id.presence || (structure.default? ? RecommandConfig.company_id : nil)
  end

  def self.refreshable
    SalesInvoice.where(delivery_status: "pending").where.not(recommand_document_id: nil)
                .where(sent_at: REFRESH_WINDOW.ago..)
  end

  # L'email direct n'a pas pu partir (serveur SMTP, SES…).
  class EmailFailed < StandardError; end

  def initialize(invoice, http: nil)
    @invoice = invoice
    @http = http || self.class.default_http
  end

  # Ce qui empêche d'envoyer, en clair (vide = envoyable).
  def blockers = blocker_entries.map(&:last)

  # Les mêmes, en paires [code, message] : le code nommé sert l'API.
  def blocker_entries
    t = ->(key) { [ key.to_s, I18n.t("administratio.sales_invoices.delivery.blockers.#{key}") ] }
    reasons = []
    reasons << t.(:not_issued) unless @invoice.issued?
    if direct_email?
      reasons << t.(:no_email) if buyer_email.blank?
      return reasons
    end
    reasons << t.(:not_configured) unless RecommandConfig.api_key.present? && RecommandConfig.api_secret.present?
    reasons << t.(:no_company) if self.class.company_id_for(@invoice.structure).blank?
    reasons << t.(:no_route) if buyer_email.blank? && peppol.peppol_address.blank?
    reasons
  end

  def sendable? = blockers.empty?

  # Un particulier : pas de numéro d'entreprise, donc pas de Peppol possible.
  def direct_email? = @invoice.buyer[:vat_number].to_s.strip.blank?

  # Sous le verrou de la facture : un double POST /envoyer (ou deux onglets) ne
  # part qu'une fois. Ce que l'appelant a VU (`sent_at` de son instance) est
  # comparé à ce que la base dit une fois le verrou pris : si un autre envoi
  # est passé entre-temps, celui-ci est refusé. Un « Renvoyer » voulu (la
  # fiche relue, `sent_at` inchangé) reste permis, comme en v1.
  def deliver!(user)
    seen = horodatage(@invoice.sent_at)
    failure = nil
    @invoice.with_lock do
      raise NotSendable, I18n.t("administratio.sales_invoices.delivery.blockers.already_sent") if horodatage(@invoice.sent_at) != seen
      envoyer!(user)
    rescue EmailFailed => e
      failure = e # `delivery_error` est écrit : la transaction doit le garder, on relève après
    end
    raise failure if failure
    @invoice
  rescue RecommandClient::Error => e
    @invoice.update_columns(delivery_error: error_text(e), updated_at: Time.current)
    raise
  end

  # 2026-11-27 (Michael, facture 6) — « je l'ai envoyée par email au client par
  # ailleurs » : la facture est notée envoyée, à la date dite, sans que rien ne
  # parte. Canal `manual`, sans statut de livraison (personne ne la suit) ; on
  # n'écrase pas un envoi réel de My Semisto.
  class InvalidManualDate < StandardError; end

  def mark_sent_manually!(user, on:)
    raise NotSendable, I18n.t("administratio.sales_invoices.delivery.blockers.not_issued") unless @invoice.issued?
    raise NotSendable, I18n.t("administratio.sales_invoices.delivery.blockers.already_sent") if @invoice.sent? && !manual?
    date = on.is_a?(Date) ? on : (Date.iso8601(on.to_s) rescue nil)
    raise InvalidManualDate if date.nil? || date > Date.current || (@invoice.issue_date && date < @invoice.issue_date)

    @invoice.update!(
      sent_at: Time.zone.local(date.year, date.month, date.day, 12), sent_by: user, delivery_channel: "manual",
      delivery_address: nil, recommand_document_id: nil, delivery_status: nil, deliveries: [],
      delivery_error: nil, delivery_checked_at: nil
    )
    @invoice
  end

  # Défaire une mention manuelle (erreur de clic) ; un envoi réel ne se défait pas.
  def unmark_sent_manually!
    raise NotSendable, I18n.t("administratio.sales_invoices.delivery.blockers.not_manual") unless manual?
    @invoice.update!(sent_at: nil, sent_by: nil, delivery_channel: nil)
    @invoice
  end

  def manual? = @invoice.delivery_channel == "manual"

  # Relit chez Recommand où en est la livraison.
  def refresh!
    return @invoice if @invoice.recommand_document_id.blank?
    doc = client.document(@invoice.recommand_document_id) || {}
    @invoice.update!(delivery_status: doc["deliveryStatus"].presence || @invoice.delivery_status,
                     deliveries: Array(doc["deliveries"]).presence || @invoice.deliveries,
                     delivery_checked_at: Time.current)
    @invoice
  end

  private

  def envoyer!(user)
    reasons = blockers
    raise NotSendable, reasons if reasons.any?
    return deliver_by_email!(user) if direct_email?

    address = peppol.peppol_addresses.find { |candidate| client.verify_recipient(candidate)["isValid"] == true }
    on_peppol = address.present?
    raise NotSendable, I18n.t("administratio.sales_invoices.delivery.blockers.not_on_peppol") if !on_peppol && buyer_email.blank?

    email = buyer_email.presence && peppol.email_options(to: buyer_email)
    email = email.merge(when: "on_peppol_failure") if email && on_peppol
    response = client.send_document(document_type: peppol.document_type, document: peppol.document,
                                    recipient: on_peppol ? address : nil, email: email)
    @invoice.update!(
      sent_at: Time.current, sent_by: user, delivery_channel: on_peppol ? "peppol" : "email",
      delivery_address: on_peppol ? address : buyer_email, recommand_document_id: response["id"],
      delivery_status: response["deliveryStatus"].presence || "pending", deliveries: Array(response["deliveries"]),
      delivery_error: nil, delivery_checked_at: Time.current
    )
    @invoice
  end

  def deliver_by_email!(user)
    SalesInvoiceMailer.to_client(@invoice, to: buyer_email).deliver_now
    @invoice.update!(
      sent_at: Time.current, sent_by: user, delivery_channel: "email", delivery_address: buyer_email,
      recommand_document_id: nil, delivery_status: "delivered",
      deliveries: [ { "channel" => "email", "address" => buyer_email, "status" => "delivered" } ],
      delivery_error: nil, delivery_checked_at: nil # rien à relire : remis au serveur d'envoi, c'est tout ce qu'on saura
    )
    @invoice
  rescue StandardError => e
    raise if e.is_a?(ActiveRecord::ActiveRecordError)
    @invoice.update_columns(delivery_error: e.message.to_s.truncate(2000), updated_at: Time.current)
    raise EmailFailed, e.message
  end

  # Le microseconde près : ce que la base garde, pour comparer avec une valeur
  # posée en mémoire (nanosecondes).
  def horodatage(time) = time && (time.to_r * 1_000_000).floor

  def peppol = @peppol ||= SalesInvoicePeppol.new(@invoice)

  def buyer_email = @invoice.buyer[:email].to_s.strip

  def client
    @client ||= RecommandClient.from_config(company_id: self.class.company_id_for(@invoice.structure), http: @http)
  end

  def error_text(error)
    [ error.message, *error.details ].join("\n").truncate(2000)
  end
end
