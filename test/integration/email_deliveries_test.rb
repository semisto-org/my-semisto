require "test_helper"

# Journal des emails envoyés (demande de Michael, 2026-10-27).
#
# Le cas d'origine : une personne ajoutée en contact, promue membre, reçoit son
# email de bienvenue, demande son lien de connexion… et dit n'avoir rien reçu.
# Sans journal, impossible de savoir si l'app a envoyé quelque chose. Ces tests
# fixent : 1) chaque email remis laisse une ligne (envoyé / échec), sans le
# contenu ; 2) une demande de lien ou de code RETENUE pour une personne connue
# laisse une ligne « non envoyé » avec sa raison ; 3) l'écran et l'API ne
# montrent que les adresses des personnes du hub, aux seuls admins.
class EmailDeliveriesTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper
  include ActiveJob::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @membre = users(:two)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def bearer(user, hub)
    { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: hub, name: "journal-#{SecureRandom.hex(3)}").raw_token}" }
  end

  def json = JSON.parse(response.body)

  # ── Ce que le mailer journalise ────────────────────────────────────────────

  test "un lien de connexion remis laisse une ligne « envoyé », sans sujet ni corps" do
    perform_enqueued_jobs do
      post "/my/login", params: { email: "one@example.com" }
    end

    ligne = EmailDelivery.sole
    assert_equal [ "one@example.com", "MySemistoMailer", "login_link", "sent" ],
                 [ ligne.recipient, ligne.mailer, ligne.action, ligne.status ]
    assert ligne.message_id.present?, "le Message-ID permet de retrouver l'envoi chez le fournisseur"
    assert_equal "Lien de connexion My Semisto", ligne.kind_label
    assert ligne.sign_in?
    assert_not EmailDelivery.column_names.include?("subject"), "le sujet du code porte le code : jamais gardé"
    assert_not EmailDelivery.column_names.include?("body")
  end

  test "un refus du serveur SMTP laisse une ligne « échec » avec l'erreur, et l'erreur remonte au job" do
    refus = Object.new
    def refus.settings = {}
    def refus.deliver!(_mail) = raise(Net::SMTPFatalError, "554 Message rejected: address blacklisted")
    stub_singleton(Mail::TestMailer, :new, ->(*) { refus }) do
      assert_raises(Net::SMTPFatalError) do
        MySemistoMailer.login_link(members(:one_member)).deliver_now
      end
    end

    ligne = EmailDelivery.sole
    assert_equal "failed", ligne.status
    assert_match "554 Message rejected", ligne.error_message
    assert_match "Net::SMTPFatalError", ligne.error_message
  end

  test "une action qui renonce (pas de mail) ne journalise rien" do
    MySemistoMailer.semos_flagged(member: members(:one_member), flag_ids: []).deliver_now
    assert_equal 0, EmailDelivery.count
  end

  test "un journal en panne n'empêche jamais l'email de partir" do
    stub_singleton(EmailDelivery, :insert_all, ->(*) { raise ActiveRecord::StatementInvalid, "boom" }) do
      assert_emails 1 do
        MySemistoMailer.login_link(members(:one_member)).deliver_now
      end
    end
  end

  # ── Les demandes retenues (le cas de Coralie) ───────────────────────────────

  test "lien demandé par un membre sans accès au portail : ligne « non envoyé », réponse inchangée" do
    sans_acces = Member.create!(email: "sans.acces@example.com", name: "Sans Accès")

    assert_no_enqueued_emails do
      post "/my/login", params: { email: "Sans.Acces@example.com" }
    end
    assert_redirected_to "/my/login"

    ligne = EmailDelivery.sole
    assert_equal [ sans_acces.email, "skipped", "no_portal_access" ], [ ligne.recipient, ligne.status, ligne.reason ]
  end

  test "une adresse inconnue ne laisse aucune trace (elle n'appartient à aucun hub)" do
    post "/my/login", params: { email: "fantome@example.com" }
    assert_equal 0, EmailDelivery.count
  end

  test "plafond de demandes atteint pour un membre : ligne « non envoyé » rate_limited" do
    MySemisto::AuthThrottle::EMAIL_LIMIT.times { post "/my/login", params: { email: "one@example.com" } }
    post "/my/login", params: { email: "one@example.com" }
    assert_response :too_many_requests

    assert_equal [ "rate_limited" ], EmailDelivery.where(status: "skipped").pluck(:reason)
  end

  test "code demandé sur l'écran de l'app par un membre SANS compte : ligne no_account" do
    Member.create!(email: "membre.sans.compte@example.com", name: "Sans Compte")
    LoginCodeDeliveryJob.perform_now("membre.sans.compte@example.com")

    ligne = EmailDelivery.sole
    assert_equal [ "LoginCodesMailer", "sign_in", "skipped", "no_account" ],
                 [ ligne.mailer, ligne.action, ligne.status, ligne.reason ]
  end

  test "membre de l'ASBL SANS compte sur l'écran de l'app : il reçoit son lien My Semisto" do
    membre = Member.create!(email: "benevole@exemple.org", name: "Bénévole Sans Compte")
    @hub.member_enrollments.create!(member: membre, membership_type: "adherent")
    assert membre.portal_reachable?

    assert_emails 1 do
      LoginCodeDeliveryJob.perform_now("Benevole@exemple.org")
    end

    ligne = EmailDelivery.sole
    assert_equal [ "benevole@exemple.org", "MySemistoMailer", "login_link", "sent" ],
                 [ ligne.recipient, ligne.mailer, ligne.action, ligne.status ]
    assert_match "/auth/verify?token=", ActionMailer::Base.deliveries.last.body.encoded
  end

  test "membre sans compte au plafond de demandes : rien ne part, ligne rate_limited" do
    membre = Member.create!(email: "presse@exemple.org", name: "Pressé")
    @hub.member_enrollments.create!(member: membre, membership_type: "adherent")
    MySemisto::AuthThrottle::EMAIL_LIMIT.times { MySemisto::AuthThrottle.email_exceeded?("presse@exemple.org") }

    assert_no_emails { LoginCodeDeliveryJob.perform_now("presse@exemple.org") }
    assert_equal [ "rate_limited" ], EmailDelivery.pluck(:reason)
  end

  test "code de connexion envoyé à un compte : ligne « envoyé »" do
    LoginCodeDeliveryJob.perform_now(@admin.email_address)
    ligne = EmailDelivery.sole
    assert_equal [ @admin.email_address, "sent" ], [ ligne.recipient, ligne.status ]
  end

  # ── L'écran ────────────────────────────────────────────────────────────────

  test "la page d'accueil des Réglages mène au journal des emails" do
    sign_in_as(@admin)
    post switch_hub_path(@hub)
    get hub_settings_root_path(ancienne: 1)
    assert_select "[data-testid=hub-settings-email-deliveries-link]"
  end

  test "un simple membre n'a pas accès à l'écran" do
    sign_in_as(@membre)
    get hub_settings_email_deliveries_path
    assert_redirected_to root_path
  end

  test "isolation : un email vers une personne d'un AUTRE hub est invisible" do
    autre = Member.create!(email: "catalan@example.com", name: "Catalan")
    hubs(:catalunya).member_enrollments.create!(member: autre, membership_type: "adherent")
    EmailDelivery.record!(mailer: "MySemistoMailer", action: "login_link", recipients: [ autre.email ], status: "sent")

    assert_empty EmailDelivery.for_hub(@hub)
    assert_equal [ autre.email ], EmailDelivery.for_hub(hubs(:catalunya)).pluck(:recipient)
  end

  test "un contact du hub est dans le périmètre (adresse mise en minuscules)" do
    Contact.create!(hub: @hub, kind: "person", first_name: "Coralie", last_name: "Haddadi", email: "Coralie@Example.com")
    EmailDelivery.record!(mailer: "MembershipMailer", action: "welcome", recipients: [ "coralie@example.com" ], status: "sent")
    assert_equal [ "coralie@example.com" ], EmailDelivery.for_hub(@hub).pluck(:recipient)
  end

  # ── L'API ──────────────────────────────────────────────────────────────────

  test "GET /api/v1/hub_settings/email_deliveries : admins seulement, mêmes filtres" do
    EmailDelivery.record!(mailer: "MySemistoMailer", action: "login_link", recipients: [ "one@example.com" ], status: "sent")
    EmailDelivery.record!(mailer: "MembershipMailer", action: "welcome", recipients: [ "one@example.com" ], status: "sent")

    get "/api/v1/hub_settings/email_deliveries", headers: bearer(@admin, @hub), params: { kind: "sign_in" }
    assert_response :success
    assert_equal [ "MySemistoMailer#login_link" ], json["email_deliveries"].map { |d| d["kind"] }
    assert_equal "Lien de connexion My Semisto", json["email_deliveries"].first["kind_label"]

    get "/api/v1/hub_settings/email_deliveries", headers: bearer(@membre, @hub)
    assert_response :forbidden

    get "/api/v1/openapi", headers: bearer(@admin, @hub)
    assert JSON.parse(response.body)["paths"].key?("/hub_settings/email_deliveries")
  end

  # ── Rétention ──────────────────────────────────────────────────────────────

  test "la purge retire les lignes de plus de 180 jours" do
    EmailDelivery.record!(mailer: "M", action: "a", recipients: [ "vieux@example.com" ], status: "sent")
    EmailDelivery.update_all(created_at: 181.days.ago)
    EmailDelivery.record!(mailer: "M", action: "a", recipients: [ "recent@example.com" ], status: "sent")

    EmailDeliveryPurgeJob.perform_now
    assert_equal [ "recent@example.com" ], EmailDelivery.pluck(:recipient)
  end

  # ── Chaque type d'email a son libellé français ─────────────────────────────

  test "chaque action de chaque mailer a un libellé dans email_deliveries.kinds" do
    Rails.application.eager_load!
    manquants = ApplicationMailer.descendants.flat_map do |mailer|
      mailer.action_methods.map { |action| "#{mailer.name.underscore}.#{action}" }
    end.reject { |cle| I18n.exists?("email_deliveries.kinds.#{cle}", :fr) }
    assert_empty manquants, "libellés manquants dans config/locales/email_deliveries.fr.yml"
  end
end
