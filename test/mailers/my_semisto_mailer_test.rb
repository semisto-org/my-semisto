require "test_helper"

# ISC-210.3 — email « lien de connexion » du portail My Semisto.
class MySemistoMailerTest < ActionMailer::TestCase
  setup do
    @member = members(:one_member) # one@example.com
  end

  test "the login link email has the exact subject and targets the member" do
    mail = MySemistoMailer.login_link(@member)
    assert_equal [ "one@example.com" ], mail.to
    assert_equal "My Semisto / Connexion à ton compte", mail.subject
  end

  test "the email contains the signed verify link and the parity copy" do
    mail = MySemistoMailer.login_link(@member)
    html = mail.html_part.body.decoded # décodé UTF-8 (le brut est quoted-printable)
    text = mail.text_part.body.decoded

    assert_match "auth/verify?token=", html
    assert_match "auth/verify?token=", text
    assert_match I18n.t("my_semisto.mailer.login_link.button"), html # « Accéder à My Semisto »
    assert_match "3 jours", html                                     # « Ce lien est valable 3 jours. »
  end

  test "the verify link resolves back to the member" do
    mail  = MySemistoMailer.login_link(@member)
    token = mail.html_part.body.decoded[%r{auth/verify\?token=([^"&\s<]+)}, 1]
    token = CGI.unescape(token.to_s)
    assert_equal @member, MySemisto::Token.verify(token)
  end
end
