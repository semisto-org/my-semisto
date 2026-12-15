# 2026-12-15 : les e-mails d'une commande entreprise de bons-cadeaux, tous à la
# personne de contact.
#
#   received : la commande est enregistrée ; la facture suit (Peppol ou e-mail)
#              et les bons partiront dès son paiement ;
#   vouchers : la facture est payée : tous les bons, en un PDF (une page par
#              bon), et le récapitulatif des codes.
class GiftVoucherOrderMailer < ApplicationMailer
  helper AdministratioHelper # eur_cents

  def received(order)
    @order = order
    @url = order_url(order)
    mail(to: order.contact_email, subject: t("gift_vouchers.business.mailer.received.subject", company: order.company_name))
  end

  def vouchers(order)
    @order = order
    @url = order_url(order)
    @vouchers = order.gift_vouchers.includes(:kind).to_a
    attachments[GiftVoucherPdf.order_filename(order)] = { mime_type: "application/pdf", content: GiftVoucherPdf.render_many(@vouchers) }
    mail(to: order.contact_email, subject: t("gift_vouchers.business.mailer.vouchers.subject", count: @vouchers.size))
  end

  private

  def order_url(order)
    Rails.application.routes.url_helpers.public_gift_voucher_order_url(order.access_token, **ActionMailer::Base.default_url_options)
  end
end
