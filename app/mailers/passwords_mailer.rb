class PasswordsMailer < ApplicationMailer
  # `from_admin` — ce lien part-il parce qu'UN AUTRE a agi (un admin qui dépanne
  # un membre, un hub qui naît avec son premier admin) plutôt que parce que la
  # personne vient de cliquer « mot de passe oublié » ? Alors elle n'est pas
  # devant son écran au moment de l'envoi, et les 15 minutes du jeton de reset
  # lui livrent un lien déjà mort : on lui envoie le jeton d'invitation, valable
  # 10 jours (cf. User::INVITATION_TOKEN_EXPIRES_IN). Le reset self-service, lui,
  # garde sa fenêtre courte.
  # `to:` — la boîte où la personne a demandé le lien (une adresse secondaire,
  # 2026-10-21). Par défaut, son adresse principale.
  def reset(user, from_admin: false, to: nil)
    @user = user
    @token = from_admin ? user.invitation_token : user.password_reset_token
    @expires_in = from_admin ? User::INVITATION_TOKEN_EXPIRES_IN : user.password_reset_token_expires_in
    mail_confidentiel subject: t("mailers.password_reset.subject"), to: to.presence || user.email_address
  end
end
