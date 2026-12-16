require "test_helper"

# Epic #355 P6 (révise P.0) — le gate My Semisto est l'ADHÉSION ASBL : être membre
# = avoir au moins un MemberEnrollment (`Member#asbl_member?`). Doctrine « droits
# live » inchangée : le jeton porte l'identité seule, l'accès est ré-évalué à chaque
# requête ; une session vivante est coupée dès que l'adhésion est retirée.
# L'ancien toggle Contacto est devenu une PROMOTION une-direction : adhérer (adhésion
# offerte 0 € + email de bienvenue), jamais désactiver (retirer une adhésion est un
# geste d'administration, pas un switch). L'impersonation admin passe outre.
class MySemistoPortalOptInTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    @enabled  = members(:one_member) # adhésions fixtures (wallonie + catalunya)
    @disabled = Member.create!(email: "off@example.com", name: "Off", locale: "fr") # aucune adhésion
    # Admin pour la promotion (fiche contact Contacto).
    @admin = users(:one)
    @hub   = @admin.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @admin, interface: "contacto", hub: @hub)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  # ── Gating : demande de lien ────────────────────────────────────────────────
  test "un non-membre ASBL : demande de lien → aucun mail, réponse identique" do
    assert_no_enqueued_emails do
      post "/my/login", params: { email: @disabled.email }
    end
    assert_redirected_to "/my/login"
    assert_equal I18n.t("my_semisto.auth.link_sent"), flash[:notice]
  end

  test "un membre ASBL : demande de lien → un mail (contraste)" do
    assert_enqueued_emails 1 do
      post "/my/login", params: { email: @enabled.email }
    end
    assert_redirected_to "/my/login"
  end

  # ── Gating : verify ─────────────────────────────────────────────────────────
  test "jeton login valide d'un non-membre ASBL → refus générique, aucune session" do
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(@disabled) }
    assert_redirected_to new_session_path
    assert_equal I18n.t("my_semisto.auth.invalid_link"), flash[:alert]

    get "/my" # aucune session posée
    assert_redirected_to "/my/login"
  end

  test "jeton one-click valide d'un non-membre ASBL → aucune session" do
    get "/my/auth/verify", params: { token: MySemisto::Token.generate_one_click_token(@disabled) }
    assert_redirected_to new_session_path
    get "/my"
    assert_redirected_to "/my/login"
  end

  # ── Doctrine live : session vivante coupée au retrait de l'adhésion ─────────
  test "une session vivante est coupée à la requête suivante quand l'adhésion est retirée" do
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(@enabled) }
    get "/my"
    assert_redirected_to "/app", "le membre ASBL accède au portail (son accueil est dans l'app)"

    @enabled.member_enrollments.destroy_all # l'admin retire l'adhésion

    get "/my"
    assert_redirected_to "/my/login", "droits ré-évalués live → session coupée"
  end

  # ── Impersonation admin : passe outre le gate adhésion ──────────────────────
  test "l'impersonation admin ouvre le portail d'un non-membre ASBL et la session tient" do
    get "/my/auth/verify",
        params: { token: MySemisto::Token.generate_impersonation_token(@disabled) }
    assert_redirected_to "/my"

    get "/my"
    assert_redirected_to "/app", "l'impersonation échappe au gate adhésion (outil d'admin) : l'app, sur l'espace du membre"
    get "/api/v1/me"
    assert_response :success
    assert_equal true, JSON.parse(response.body).dig("me", "portal_impersonation")
  end

  # ── Promotion admin sur la fiche contact (ex-toggle) ────────────────────────
  test "la promotion admin crée l'adhésion adhérent, trace my_semisto.portal_enabled et enfile l'email de bienvenue" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin",
                                    email: @disabled.email, member: @disabled)
    sign_in_as @admin

    assert_difference [ -> { Event.where(action: "my_semisto.portal_enabled").count },
                        -> { @disabled.member_enrollments.count } ], 1 do
      assert_enqueued_emails 1 do
        patch portal_access_contacto_contact_path(contact)
      end
    end
    assert_redirected_to contacto_contact_path(contact)
    assert_equal I18n.t("flash.contacts.promoted_to_member"), flash[:notice]

    assert @disabled.reload.asbl_member?, "l'accès portail est ouvert (adhésion posée)"
    enrollment = @disabled.member_enrollments.find_by(hub: @hub)
    assert_equal "adherent", enrollment.membership_type
    assert_equal :offered, enrollment.fee_status, "cotisation offerte 0 € posée"
    assert_equal @admin, Event.where(action: "my_semisto.portal_enabled").last.actor
  end

  test "re-clic sur un membre déjà adhérent : aucune nouvelle adhésion, flash déjà membre, aucun event" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin",
                                    email: @disabled.email, member: @disabled)
    MemberEnrollment.create!(member: @disabled, hub: @hub, status: "active", membership_type: "adherent")
    sign_in_as @admin

    assert_no_difference [ -> { MemberEnrollment.count },
                           -> { Event.where("action LIKE 'my_semisto.portal_%'").count } ] do
      assert_no_enqueued_emails do
        patch portal_access_contacto_contact_path(contact)
      end
    end
    assert_redirected_to contacto_contact_path(contact)
    assert_equal I18n.t("flash.contacts.already_member"), flash[:notice]
    assert @disabled.reload.asbl_member?, "la désactivation n'existe plus — l'adhésion reste"
  end

  test "la promotion admin sur un contact sans membre le crée, le relie et l'enrôle" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Noé", last_name: "Sans",
                                    email: "noe-sans-membre@example.com")
    sign_in_as @admin

    patch portal_access_contacto_contact_path(contact)
    member = contact.reload.member
    assert_not_nil member, "un Member est créé et relié au contact"
    assert member.asbl_member?, "l'adhésion adhérent est posée"
  end

  test "un non-admin ne peut pas promouvoir (403)" do
    wallonie = hubs(:wallonie)
    InterfaceGrant.create!(user: users(:two), interface: "contacto", hub: wallonie)
    contact = wallonie.contacts.create!(kind: "person", first_name: "Léa", last_name: "M",
                                        email: "lea2@example.com", member: members(:two_member))
    sign_in_as users(:two) # simple membre de wallonie
    patch portal_access_contacto_contact_path(contact)
    assert_response :forbidden
  end

  # ── #264 révisé P6 : promotion inline depuis le tableau (Turbo Stream) ───────
  test "la promotion en Turbo Stream remplace la seule cellule et affiche « Membre ASBL »" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin",
                                    email: @disabled.email, member: @disabled)
    sign_in_as @admin

    patch portal_access_contacto_contact_path(contact), as: :turbo_stream
    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_match ActionView::RecordIdentifier.dom_id(contact, :portal_access), response.body
    assert_match "portal-access-member", response.body, "la cellule affiche l'état « Membre ASBL »"
    assert @disabled.reload.asbl_member?, "l'adhésion est posée"
  end

  test "la promotion relie member_id quand le Member existe déjà par e-mail (répare le lien CRM)" do
    ghost = Member.create!(email: "ghost@example.com", name: "Ghost", locale: "fr")
    contact = @hub.contacts.create!(kind: "person", first_name: "Lien", last_name: "Manquant",
                                    email: "ghost@example.com") # member_id nil au départ
    sign_in_as @admin

    patch portal_access_contacto_contact_path(contact)
    assert_equal ghost.id, contact.reload.member_id, "member_id est posé (lien CRM réparé)"
    assert ghost.reload.asbl_member?, "le membre existant est enrôlé"
  end
end
