require "test_helper"

# ISC-1556 — l'email : un lien, un code, une durée, et le gabarit partagé.
class LoginCodesMailerTest < ActionMailer::TestCase
  test "le job émet la paire, l'écrit dans l'email, et l'email la porte en texte comme en HTML" do
    user = users(:one)
    LoginCodeDeliveryJob.perform_now(user.email_address)

    mail = ActionMailer::Base.deliveries.last
    assert_equal [ user.email_address ], mail.to
    texte = mail.text_part.body.decoded
    code = texte[/^(\d{6})$/, 1]
    token = texte[/token=([\w-]{40,})/, 1]

    assert_equal user.login_codes.last.token_digest, LoginCode.digest_token(token)
    assert_equal user, LoginCode.redeem_code(user.email_address, code), "le code de l'email est bien celui de la ligne"
    assert_includes mail.html_part.body.decoded, code
    assert_includes mail.subject, code
  end

  test "rien ne part pour une adresse inconnue" do
    assert_no_emails { LoginCodeDeliveryJob.perform_now("personne@example.com") }
    assert_equal 0, LoginCode.count
  end

  test "rien ne part pour une IA" do
    assert_no_emails { LoginCodeDeliveryJob.perform_now(User.nova.email_address) }
  end
end
