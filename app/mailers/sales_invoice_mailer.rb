# 2026-11-03 — une facture envoyée par email DIRECTEMENT depuis My Semisto, à un
# client sans numéro d'entreprise (particulier). Michael : « pas besoin que ça
# parte via Recommand ». Recommand exige rue, code postal et ville même pour un
# simple email ; un particulier n'a souvent pas d'adresse connue, et il n'est de
# toute façon pas sur Peppol.
#
# Même texte que l'email de Recommand (`InvoiceEmailTemplate`, par structure et
# par pôle), même PDF : celui figé à l'émission. Réponse vers l'adresse de la
# structure quand elle en a une.
class SalesInvoiceMailer < ApplicationMailer
  layout false

  def to_client(invoice, to:)
    message = InvoiceEmailTemplate.render(invoice)
    structure = invoice.structure
    pdf = invoice.pdf.attached? ? invoice.pdf.download : SalesInvoicePdf.new(invoice).render
    attachments[invoice.pdf_filename] = { mime_type: "application/pdf", content: pdf }
    @html = message[:html]
    @text = ActionController::Base.helpers.strip_tags(@html.gsub(%r{</p>|<br\s*/?>}i, "\n")).gsub(/\n{3,}/, "\n\n").strip

    headers = { to: to, subject: message[:subject] }
    from = ENV["MAILER_FROM"].presence
    headers[:from] = email_address_with_name(from, structure.name) if from && from !~ /</
    headers[:reply_to] = structure.email if structure.email.present?
    mail(**headers)
  end
end
