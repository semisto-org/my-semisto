# Envoie le résumé quotidien aux personnes qui l'ont activé.
# Planifié par Solid Queue (config/recurring.yml, 8 h). L'envoi en production
# suppose SMTP/SES configuré ; sans ça Action Mailer ne fait rien.
#
# #803 — le job n'interroge plus les notifications non lues. Il itère les opt-in
# et c'est l'ACTIVITÉ de la veille qui déclenche l'envoi, pas l'état de la cloche :
# filtrer sur `Notification.unread` privait du résumé exactement les personnes qui
# tiennent leurs notifications à jour.
#
# Le vide est tranché ICI, avant `deliver_later`. Un mailer qui renonce en cours de
# route rend un `NullMail` — mais la file a déjà accepté un job de livraison, et
# « aucune activité » se serait soldé par un job par personne et par matin, à ne
# rien faire. Le mailer garde tout de même sa garde : il est appelable de partout.
class DigestJob < ApplicationJob
  queue_as :default

  def perform
    # Digest coupé par défaut (2026-07-23) : seuls les utilisateurs avec le flag
    # daily_digest_enabled le reçoivent (aujourd'hui : Michael uniquement).
    User.where(kind: "human", daily_digest_enabled: true).find_each do |user|
      next if DailyDigest.new(user: user).empty?

      DigestMailer.daily(user).deliver_later
    end
  end
end
