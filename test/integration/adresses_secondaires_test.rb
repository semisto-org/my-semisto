require "test_helper"

# 2026-10-21 — les adresses SECONDAIRES, de bout en bout : on en ajoute une
# (soi-même ou un admin), on la confirme depuis sa boîte, puis elle ouvre toutes
# les portes de connexion et retrouve la même adhésion — sans jamais détourner
# les notifications de l'adresse principale.
class AdressesSecondairesTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @user = users(:one)
    @member = @user.member
    @gmail = "one.perso@exemple.org"
    ActionMailer::Base.deliveries.clear
    MySemisto::AuthThrottle.reset!
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def confirmed_secondary!
    @member.secondary_emails.create!(email: @gmail, confirmed_at: Time.current)
  end

  def lien_de_confirmation
    mail = ActionMailer::Base.deliveries.find { |m| m.to == [ @gmail ] }
    assert mail, "le lien de confirmation part à la nouvelle adresse"
    mail.text_part.body.decoded[/token=([^\s&]+)/, 1].then { CGI.unescape(_1) }
  end

  test "Mon compte : ajouter, confirmer depuis sa boîte, puis se connecter avec" do
    sign_in_as @user
    get account_path
    assert_redirected_to "/app/account" # l'adresse principale se lit sur l'écran React (API du compte)

    perform_enqueued_jobs do
      post emails_account_path, params: { member_email: { email: "One.Perso@exemple.org" } }
    end
    assert_redirected_to account_path(anchor: "adresses")
    me = @member.secondary_emails.sole
    assert_not me.confirmed?
    assert_equal [ [ @gmail ], [ @user.email_address ] ].sort, ActionMailer::Base.deliveries.map(&:to).sort,
                 "confirmation à la nouvelle adresse, avis à la principale"

    # Tant que non confirmée : n'ouvre rien.
    delete session_path
    post session_path, params: { email_address: @gmail, password: "password" }
    assert_redirected_to %r{/session/new\?.*with=password}

    token = lien_de_confirmation
    get member_email_confirmation_path(token: token)
    assert_response :success
    assert_not me.reload.confirmed?, "le GET ne confirme rien (scanners de messagerie)"
    post member_email_confirmation_path, params: { token: token }
    assert_select "[data-testid=member-email-confirmed]"
    assert me.reload.confirmed?

    post session_path, params: { email_address: @gmail, password: "password" }
    assert_redirected_to accueil_path
    assert cookies[:session_id]
  end

  test "une adresse déjà à quelqu'un d'autre est refusée à l'écran" do
    sign_in_as @user
    post emails_account_path, params: { member_email: { email: users(:two).email_address } }
    assert_response :unprocessable_entity
    assert_select "[data-testid=member-email-error]", text: /appartient déjà/
    assert_empty @member.secondary_emails
  end

  test "lien ou code de connexion : l'email part à l'adresse tapée, le code se saisit avec elle" do
    confirmed_secondary!
    perform_enqueued_jobs { post login_code_path, params: { email_address: @gmail } }
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ @gmail ], mail.to
    code = mail.text_part.body.decoded[/^(\d{6})$/, 1]

    post code_login_code_path, params: { email_address: @gmail, code: code }
    assert_redirected_to accueil_path
  end

  test "mot de passe oublié avec la secondaire : le lien part à la secondaire" do
    confirmed_secondary!
    perform_enqueued_jobs { post passwords_path, params: { email_address: @gmail } }
    assert_equal [ @gmail ], ActionMailer::Base.deliveries.last.to
  end

  test "My Semisto : le lien de connexion part à l'adresse secondaire tapée" do
    confirmed_secondary!
    perform_enqueued_jobs { post "/my/login", params: { email: @gmail } }
    assert_equal [ @gmail ], ActionMailer::Base.deliveries.last.to
  end

  test "admin : ajoute la Gmail d'un membre sans compte depuis Administratif › Membres, puis la rend principale" do
    hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: hub)
    Membership.find_by!(user: @user, hub: hub).update!(role: "admin")
    enrollment = MemberEnrollment.enroll!(hub: hub, email: "sans.compte@exemple.org", name: "Sans Compte", membership_type: "adherent")
    membre = enrollment.member
    assert_nil User.find_by(member_id: membre.id)

    # La page des adresses est la section « Adresses e-mail » du tiroir de la fiche (écran React).
    get edit_emails_administratio_member_path(enrollment)
    assert_redirected_to "/app/administration/members?intent=addresses&record=#{enrollment.id}"
    perform_enqueued_jobs do
      post add_email_administratio_member_path(enrollment), params: { member_email: { email: "sans.compte.perso@exemple.org" } }
    end
    assert_redirected_to edit_emails_administratio_member_path(enrollment)
    me = membre.secondary_emails.sole
    assert_includes ActionMailer::Base.deliveries.map(&:to), [ "sans.compte.perso@exemple.org" ]

    patch primary_email_administratio_member_path(enrollment, email_id: me.id)
    assert_equal "sans.compte@exemple.org", membre.reload.email, "non confirmée : on ne la rend pas principale"

    me.confirm!
    patch primary_email_administratio_member_path(enrollment, email_id: me.id)
    assert_equal "sans.compte.perso@exemple.org", membre.reload.email

    # La liste est l'écran React : « + 1 autre adresse » vient de l'API de la liste.
    get "/api/v1/my/administration/members"
    assert_equal 1, response.parsed_body.dig("administratif_membres", "lignes").find { _1["id"] == enrollment.id }["autres_adresses"]
  end

  # #98 : ajouter une adresse à quelqu'un qui a un compte, c'est pouvoir
  # réinitialiser son mot de passe. Ses adresses, c'est lui qui les gère.
  test "admin : les adresses d'un membre qui a un compte se gèrent depuis « Mon compte », pas d'ici" do
    hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: hub)
    Membership.find_by!(user: @user, hub: hub).update!(role: "admin")
    designer = users(:two)
    enrollment = hub.member_enrollments.find_by(member: designer.member) ||
                 hub.member_enrollments.create!(member: designer.member, membership_type: "adherent", joined_on: Date.current)

    get edit_emails_administratio_member_path(enrollment)
    assert_redirected_to administratio_members_path(piece: enrollment.id)
    assert_match(/Mon compte/, flash[:alert])
    perform_enqueued_jobs do
      post add_email_administratio_member_path(enrollment), params: { member_email: { email: "two.design@exemple.org" } }
    end
    assert_redirected_to administratio_members_path(piece: enrollment.id)
    assert_empty designer.member.reload.secondary_emails
    assert_not_includes ActionMailer::Base.deliveries.map(&:to), [ "two.design@exemple.org" ]
  end

  # #98 — l'adresse posée AVANT le compte : un admin ajoute la sienne à un membre
  # sans compte et la confirme ; le compte est créé ensuite. Elle ne doit pas
  # ouvrir la porte de ce compte.
  test "une secondaire posée avant le compte ne survit pas à sa création : ni connexion, ni mot de passe oublié" do
    hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: hub)
    Membership.find_by!(user: @user, hub: hub).update!(role: "admin")
    enrollment = MemberEnrollment.enroll!(hub: hub, email: "future.victime@exemple.org", name: "Future Victime", membership_type: "adherent")
    attaquant = "attaquant.boite@exemple.org"

    post add_email_administratio_member_path(enrollment), params: { member_email: { email: attaquant } }
    enrollment.member.secondary_emails.sole.confirm!
    assert_equal enrollment.member, Member.find_by_any_email(attaquant), "le décor : la secondaire est confirmée"

    perform_enqueued_jobs { post create_user_account_administratio_member_path(enrollment) }
    victime = User.find_by!(member_id: enrollment.member_id)
    assert_empty enrollment.member.reload.secondary_emails
    assert_nil User.find_by_any_email(attaquant)
    assert_equal victime, User.find_by_any_email("future.victime@exemple.org")

    delete session_path
    ActionMailer::Base.deliveries.clear
    perform_enqueued_jobs { post passwords_path, params: { email_address: attaquant } }
    assert_empty ActionMailer::Base.deliveries, "aucun lien de réinitialisation ne part"
  end

  test "un compte qui naît sur une fiche (inscription, invitation) emporte aussi les secondaires en attente" do
    member = Member.create!(email: "sans.compte.2@exemple.org", name: "Sans Compte")
    member.secondary_emails.create!(email: "posee.par.un.autre@exemple.org")
    member.secondary_emails.create!(email: "confirmee.par.un.autre@exemple.org", confirmed_at: Time.current)
    member.promote_to_user!(password: SecureRandom.hex(16))
    assert_empty member.reload.secondary_emails
  end

  test "membre non admin : ne gère pas les adresses d'un autre" do
    hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: hub)
    Membership.find_by!(user: @user, hub: hub).update_column(:role, "member")
    enrollment = MemberEnrollment.enroll!(hub: hub, email: "sans.compte@exemple.org", name: "Sans Compte", membership_type: "adherent")

    post add_email_administratio_member_path(enrollment), params: { member_email: { email: "intrus@exemple.org" } }
    assert_redirected_to administratio_members_path(piece: enrollment.id)
    assert_match(/admins du hub/, flash[:alert])
    assert_empty enrollment.member.reload.secondary_emails
  end

  test "adhésion en ligne avec la secondaire : la cotisation rejoint l'adhésion existante" do
    confirmed_secondary!
    hub = hubs(:wallonie)
    MembershipFeeRate.where(hub: hub).delete_all
    hub.membership_fee_rates.create!(membership_type: "adherent", amount_cents: 2000, valid_from: Date.new(2026, 1, 1))
    hub.member_enrollments.find_or_create_by!(member: @member) { |e| e.membership_type = "adherent"; e.joined_on = Date.current }

    application = MembershipApplication.submit!(hub: hub, name: "One", email: @gmail, level: "graine", consent: "1")
    payment = application.pending_payment
    assert_no_difference -> { Member.count } do
      assert_no_difference -> { MemberEnrollment.count } do
        payment.mark_paid!
      end
    end
  end

  test "l'API expose les adresses secondaires, et retrouve la personne par l'une d'elles" do
    confirmed_secondary!
    @member.secondary_emails.create!(email: "one.attente@example.com")
    token = ApiToken.create!(user: @user, hub: hubs(:wallonie), name: "cli")
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    get "/api/v1/members", params: { email: @gmail.upcase }, headers: auth
    assert_response :success
    members = response.parsed_body["members"]
    assert_equal [ @member.id ], members.map { _1["id"] }
    assert_equal [ [ @gmail, true ], [ "one.attente@example.com", false ] ],
                 members.first["secondary_emails"].map { [ _1["email"], _1["confirmed"] ] }

    get "/api/v1/members", params: { email: "one.attente@example.com" }, headers: auth
    assert_empty response.parsed_body["members"], "une adresse en attente ne désigne personne"

    get "/api/v1/account", headers: auth
    assert_equal [ @gmail, "one.attente@example.com" ], response.parsed_body.dig("account", "secondary_emails").map { _1["email"] }
    get "/api/v1/me", headers: auth
    assert_equal [ @gmail ], response.parsed_body.dig("me", "secondary_emails")
  end
end
