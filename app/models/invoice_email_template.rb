# 2026-10-29 — le MESSAGE qui accompagne une facture envoyée par e-mail (client
# hors Peppol, ou secours d'un envoi Peppol). Michael : « modifiable par
# structure et par pôle ; un email à un client du Design Labs n'est pas
# identique à un email à un participant Academy ».
#
# Choix à l'envoi, du plus précis au plus général :
#   le modèle du pôle de la facture → celui de la structure → le texte par défaut.
#
# Objet et message portent des variables entre accolades ({numero}, {montant}…),
# remplacées à l'envoi ; une variable inconnue reste telle quelle.
class InvoiceEmailTemplate < ApplicationRecord
  VARIABLES = %w[document client type numero objet montant echeance paiement iban communication structure pole].freeze
  PATTERN = /\{([a-z_]+)\}/

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :structure
  belongs_to :pole, optional: true

  has_rich_text :body

  validates :subject, presence: true
  validates :pole_id, uniqueness: { scope: :structure_id }
  validate :same_hub

  # Le modèle qui s'applique à cette facture, ou nil (texte par défaut).
  def self.for(invoice)
    scope = where(structure_id: invoice.structure_id)
    (invoice.pole_id && scope.find_by(pole_id: invoice.pole_id)) || scope.find_by(pole_id: nil)
  end

  # Le texte par défaut, écrit avec les variables : c'est lui qui part sans
  # modèle, et lui qui pré-remplit l'éditeur.
  def self.default_subject = I18n.t("administratio.invoice_emails.default.subject")
  def self.default_body = I18n.t("administratio.invoice_emails.default.body")

  # Objet et message prêts à partir pour cette facture.
  def self.render(invoice, template = self.for(invoice))
    values = values_for(invoice)
    subject = template&.subject.presence || default_subject
    body = template&.body&.body&.to_html.presence || default_body
    { subject: replace(subject, values, html: false).squish, html: replace(body, values, html: true) }
  end

  def self.values_for(invoice)
    structure = invoice.structure
    money = ->(cents) { ActiveSupport::NumberHelper.number_to_currency(cents / 100.0, unit: "€", format: "%n %u", separator: ",", delimiter: " ") }
    kind = I18n.t(invoice.credit_note? ? "administratio.sales_invoices.kind.credit_note" : "administratio.sales_invoices.kind.invoice")
    payment = if !invoice.credit_note? && invoice.due_date && structure.iban.present?
      I18n.t("administratio.sales_invoices.delivery.email.payment", date: I18n.l(invoice.due_date), iban: structure.iban,
                                                                    communication: invoice.structured_communication)
    end
    {
      "document" => [ kind, invoice.reference ].compact.join(" "), "client" => invoice.buyer[:name], "type" => kind.downcase, "numero" => invoice.reference, "objet" => invoice.title,
      "montant" => money.(invoice.total_incl_vat_cents.to_i), "echeance" => (I18n.l(invoice.due_date) if invoice.due_date && !invoice.credit_note?),
      "paiement" => payment, "iban" => structure.iban, "communication" => (invoice.structured_communication unless invoice.credit_note?),
      "structure" => structure.name, "pole" => invoice.pole&.label
    }
  end

  def self.replace(text, values, html:)
    text.to_s.gsub(PATTERN) do |token|
      name = Regexp.last_match(1)
      next token unless VARIABLES.include?(name)
      html ? ERB::Util.html_escape(values[name].to_s) : values[name].to_s
    end.gsub(/[ \t]+([,.!?])/, '\1').gsub(%r{<p>\s*</p>}, "") # {paiement} vide : pas de paragraphe blanc
  end

  private

  def same_hub
    errors.add(:structure, :invalid) if structure && structure.hub_id != hub_id
    errors.add(:pole, :invalid) if pole && pole.hub_id != hub_id
  end
end
