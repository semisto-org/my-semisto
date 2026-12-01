# ISC-1556 — http://localhost:3000/rails/mailers/login_codes_mailer/sign_in
# Aperçu seulement : un jeton et un code d'exemple, aucune ligne en base.
class LoginCodesMailerPreview < ActionMailer::Preview
  def sign_in
    LoginCodesMailer.sign_in(User.where(kind: "human").take, token: SecureRandom.urlsafe_base64(32), code: "482917")
  end
end
