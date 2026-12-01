# 2026-10-24 — L'EMAIL ÉCRIT AUX PARTICIPANT·ES d'une session (`TrainingMessage`).
#
# SANS GABARIT, à la demande de Michael : pas de logo, pas de cadre, pas de
# bouton. Le texte tel qu'il a été écrit, puis un pied en deux lignes — le lien
# vers la page de l'activité sur My Semisto, et l'adresse avec laquelle s'y
# connecter. Il doit ressembler à un email envoyé à la main depuis Gmail.
#
# Le mailer ne fait que COMPOSER : c'est `TrainingMessages::Delivery` qui décide
# du canal (l'API Gmail de formations@, ou la livraison ordinaire de l'app) et
# des destinataires.
class TrainingMessageMailer < ApplicationMailer
  ACADEMY_INBOX = ExperienceMailer::ACADEMY_INBOX
  layout false

  # `to` / `cc` / `bcc` : les adresses, déjà décidées. `from` : l'expéditeur
  # (formations@ par Gmail, l'identité vérifiée de l'app sinon). `login_email` :
  # l'adresse à rappeler dans le pied quand le message part à UNE personne
  # (rattrapage) ; nil pour un envoi groupé.
  def compose(message, to:, from:, cc: [], bcc: [], login_email: nil)
    @message = message
    @activity = message.project
    @activity_url = MySemisto::Routing.activity_url(@activity.id)
    @login_email = login_email
    message.files.each do |file|
      attachments[file.filename.to_s] = { mime_type: file.content_type, content: file.download }
    end

    headers = { to: to, from: from, reply_to: ACADEMY_INBOX, subject: message.subject }
    headers[:cc] = cc if cc.any?
    headers[:bcc] = bcc if bcc.any?
    mail(**headers)
  end
end
