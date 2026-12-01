# Nurserio — emails FR du cycle de vie d'une commande pépinière (textes legacy
# conservés, invariant §1). JAMAIS bloquants (appelés en `deliver_later`, et chaque
# méthode renvoie tôt si l'adresse manque). Tous les libellés passent par I18n (FR livré).
class NurserioMailer < ApplicationMailer
  # À la soumission → la PÉPINIÈRE (point de retrait). `reply_to` = le client, pour que
  # la pépinière lui réponde directement. Mentionne que le stock n'est PAS encore
  # réservé (la réservation n'a lieu qu'au passage en préparation — invariant §1).
  def order_received(order)
    @order = order
    @site  = order.pickup_site
    return if @site&.contact_email.blank?

    mail to: @site.contact_email, reply_to: order.customer_email.presence,
         subject: t("nurserio.mailer.order_received.subject", number: order.order_number)
  end

  # À la soumission → le CLIENT : confirmation de la demande de réservation.
  def confirmation(order)
    @order = order
    return if order.customer_email.blank?

    mail to: order.customer_email,
         subject: t("nurserio.mailer.confirmation.subject", number: order.order_number)
  end

  # Au passage « prête » → le CLIENT : « Votre commande {n°} est prête ».
  def ready(order)
    @order = order
    return if order.customer_email.blank?

    mail to: order.customer_email,
         subject: t("nurserio.mailer.ready.subject", number: order.order_number)
  end
end
