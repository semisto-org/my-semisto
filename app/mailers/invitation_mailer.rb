# #812 — l'email d'invitation à un hub.
#
# Avant, un nouvel invité recevait un `PasswordsMailer.reset` NU : un lien de
# réinitialisation de mot de passe, sans un mot sur qui l'invitait, où, ni
# pourquoi. Reçu par quelqu'un qui n'a jamais entendu parler de Terranova, c'est
# indistinguable d'un email de phishing — et la première chose qu'on fait d'un
# email de reset qu'on n'a pas demandé, c'est le supprimer.
#
# La CCI globale de supervision (`MAIL_BCC_ALL`) est héritée d'ApplicationMailer :
# elle n'est ni redéclarée ni contournée ici.
class InvitationMailer < ApplicationMailer
  # `note` — le mot d'accompagnement facultatif de la personne qui invite. C'est
  # lui qui fait la différence entre un email système et un email de quelqu'un.
  def invite(user, hub, inviter, note = nil)
    @user = user
    @hub = hub
    @inviter = inviter
    @note = note.presence
    # Le lien de connexion est le MÊME mécanisme que le reset (jeton signé,
    # `PasswordsController`) : on ne réinvente pas un second chemin
    # d'authentification, on lui donne enfin son contexte.
    # #1187 — mais avec la durée de l'INVITATION (10 jours) : le destinataire
    # n'a rien demandé, il n'est pas devant son écran, et un lien de 15 minutes
    # lui arrive mort. Cf. User::INVITATION_TOKEN_EXPIRES_IN.
    @token = user.invitation_token
    mail_confidentiel subject: t("mailers.invitation.subject", hub: hub.name), to: user.email_address
  end
end
