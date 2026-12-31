require "test_helper"

# Défauts transverses de TOUS les mailers : expéditeur piloté par MAILER_FROM
# et copie de supervision CCI pilotée par MAIL_BCC_ALL (phase de lancement).
class ApplicationMailerTest < ActionMailer::TestCase
  setup do
    @member = members(:one_member)
  end

  test "the from address comes from MAILER_FROM" do
    with_env("MAILER_FROM" => "Semisto <no-reply@semisto.org>") do
      mail = MySemistoMailer.login_link(@member)
      assert_equal [ "no-reply@semisto.org" ], mail.from
    end
  end

  test "every email is signed My Semisto, whatever name MAILER_FROM carries" do
    [ "no-reply@semisto.org", "no-reply <no-reply@semisto.org>" ].each do |from|
      with_env("MAILER_FROM" => from) do
        mail = LoginCodesMailer.sign_in(users(:one), token: "jeton", code: "123456")
        assert_equal "My Semisto <no-reply@semisto.org>", mail[:from].value
      end
    end
  end

  test "every email carries the supervision bcc when MAIL_BCC_ALL is set" do
    with_env("MAIL_BCC_ALL" => "hello@semisto.org") do
      mail = ProjectInvitationMailer.invite(users(:one), project, users(:two))
      assert_equal [ "hello@semisto.org" ], mail.bcc
    end
  end

  # Décision Michael (2026-09-29) : les emails qui OUVRENT UNE SESSION ne
  # partent pas en copie de supervision — la boîte qui la reçoit pourrait sinon
  # entrer à la place du destinataire. Le reste du courrier garde la copie
  # (test du dessus, sur l'invitation à un projet, qui ne porte aucun jeton).
  test "sign-in emails never carry the supervision bcc" do
    with_env("MAIL_BCC_ALL" => "hello@semisto.org") do
      user = users(:one)
      confidential = {
        "code et lien de connexion" => LoginCodesMailer.sign_in(user, token: "jeton", code: "123456"),
        "réinitialisation" => PasswordsMailer.reset(user),
        "réinitialisation par un admin" => PasswordsMailer.reset(user, from_admin: true),
        "invitation à un hub" => InvitationMailer.invite(user, hubs(:wallonie), users(:two)),
        "lien My Semisto" => MySemistoMailer.login_link(@member)
      }
      confidential.each do |name, mail|
        assert_nil mail.bcc, "#{name} : copie cachée vers #{mail.bcc.inspect}"
        assert mail.to.present?, "#{name} : l'email part toujours à son destinataire"
      end
    end
  end

  test "no bcc when MAIL_BCC_ALL is absent" do
    with_env("MAIL_BCC_ALL" => nil) do
      mail = MySemistoMailer.login_link(@member)
      assert_nil mail.bcc
    end
  end

  private

  def project
    @project ||= Project.create!(hub: hubs(:wallonie), name: "Forêt de Malonne", kind: "circle", creator: users(:one))
  end

  def with_env(pairs)
    previous = pairs.keys.index_with { |k| ENV[k] }
    pairs.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
    yield
  ensure
    previous.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
  end
end
