# 2026-12-09 : les e-mails d'un bon-cadeau Academy.
#
#   purchase_confirmation : à l'acheteur·euse, au paiement : merci, et quand le
#                           bon partira (sauf s'il le reçoit lui-même tout de suite) ;
#   delivery : à qui le bon est livré, avec le PDF et les
#                           prochaines dates où il peut servir ;
#   delivered_notice : à l'acheteur·euse, quand le bon est parti chez le ou la
#                           bénéficiaire, avec une copie du PDF ;
#   reminder : deux mois avant l'échéance, s'il reste une place.
class GiftVoucherMailer < ApplicationMailer
  def purchase_confirmation(voucher)
    @voucher = voucher
    mail(to: voucher.buyer_email, subject: t("gift_vouchers.mailer.purchase_confirmation.subject", kind: voucher.kind.name))
  end

  def delivery(voucher)
    @voucher = voucher
    @sessions = voucher.upcoming_sessions
    attach_pdf(voucher)
    subject = voucher.to_buyer? ? t("gift_vouchers.mailer.delivery.subject_buyer", kind: voucher.kind.name) : t("gift_vouchers.mailer.delivery.subject", name: voucher.buyer_name)
    mail(to: voucher.holder_email, subject: subject)
  end

  def delivered_notice(voucher)
    @voucher = voucher
    attach_pdf(voucher)
    mail(to: voucher.buyer_email, subject: t("gift_vouchers.mailer.delivered_notice.subject", name: voucher.recipient_name))
  end

  def reminder(voucher)
    @voucher = voucher
    @sessions = voucher.upcoming_sessions
    mail(to: voucher.holder_email, subject: t("gift_vouchers.mailer.reminder.subject", date: I18n.l(voucher.expires_on, format: :long)))
  end

  private

  def attach_pdf(voucher)
    attachments["bon-cadeau-#{voucher.code}.pdf"] = { mime_type: "application/pdf", content: GiftVoucherPdf.new(voucher).render }
  end
end
