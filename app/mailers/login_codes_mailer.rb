# ISC-1556 — l'email de connexion sans mot de passe : un lien ET un code.
#
# Appelé en `deliver_now` depuis LoginCodeDeliveryJob, jamais en `deliver_later`
# directement : les deux secrets en clair ne doivent pas être sérialisés dans
# les arguments d'un job (cf. le commentaire du job).
class LoginCodesMailer < ApplicationMailer
  def sign_in(user, token:, code:, to: nil)
    @user = user
    @token = token
    @code = code
    @expires_in = LoginCode::EXPIRES_IN
    mail_confidentiel subject: t("mailers.login_code.subject", code: code), to: to.presence || user.email_address
  end
end
