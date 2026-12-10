require "test_helper"

# Epic #355 (P6) — My Semisto : gate adhésion, carte « Mon adhésion » du profil,
# demande « devenir effectif » (+ emails), accès aux fichiers d'AG par période.
class MySemistoMembershipTest < ActionDispatch::IntegrationTest
  include PortailSurHoteDedie

  include ActionMailer::TestHelper

  setup do
    MySemisto::AuthThrottle.reset! if defined?(MySemisto::AuthThrottle)
    @hub = hubs(:wallonie)
    @member = Member.create!(email: "adherente@example.com", name: "Alix Adhérente", locale: "fr")
    @enrollment = MemberEnrollment.create!(member: @member, hub: @hub, status: "active",
      membership_type: "adherent", joined_on: Date.new(2026, 1, 10))
  end

  def sign_in_portal(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  # ── Gate ────────────────────────────────────────────────────────────────────
  test "le gate : un membre (adhésion) entre, un non-membre est refoulé au verify" do
    sign_in_portal
    get "/my/profile"
    assert_response :success

    delete "/my/logout" # session propre avant le second essai
    sans_adhesion = Member.create!(email: "dehors@example.com", name: "De Hors", locale: "fr", portal_enabled: true)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(sans_adhesion) }
    get "/my/profile"
    assert_redirected_to "/my/login" # portal_enabled ne suffit plus : le gate est l'adhésion
  end

  test "le gate live : l'adhésion retirée coupe la session à la requête suivante" do
    sign_in_portal
    get "/my/profile"
    assert_response :success
    @member.member_enrollments.destroy_all
    get "/my/profile"
    assert_redirected_to "/my/login"
  end

  # ── Hub produit : pas une association ───────────────────────────────────────
  test "le hub produit Terranova n'ouvre aucune adhésion et n'a pas de carte" do
    produit = Hub.product!
    user = User.create!(email_address: @member.email, password: "secret-123456", first_name: "Alix", last_name: "Adhérente")
    produit.memberships.create!(user: user, role: "admin")
    refute user.reload.member.member_enrollments.exists?(hub: produit),
      "un accès au hub produit ne doit pas ouvrir d'adhésion"

    # Une adhésion posée avant la correction reste invisible.
    MemberEnrollment.create!(member: @member, hub: produit, status: "active", membership_type: "adherent")
    sign_in_portal
    get "/my/membership"
    assert_response :success
    assert_select "[data-testid=membership-card]", count: 1
    assert_no_match produit.name, response.body.scan(/data-testid="membership-card".*?<\/section>/m).join
  end

  test "une adhésion au seul hub produit n'ouvre pas l'espace membre" do
    seul = Member.create!(email: "produit@example.com", name: "Pro Duit", locale: "fr")
    MemberEnrollment.create!(member: seul, hub: Hub.product!, status: "active", membership_type: "adherent")
    refute seul.asbl_member?
  end

  # ── Profil : carte adhésion ─────────────────────────────────────────────────
  test "la carte adhésion montre le statut, la cotisation offerte via une activité, et le bouton effectif" do
    activity_fee_participant = begin
      project = Project.create!(hub: @hub, name: "Formation sol vivant", kind: "academy", creator: users(:one))
      list = project.install_tool!(kind: "participant_list", name: "Participants", creator: users(:one)).root_recording
      contact = @hub.contacts.create!(kind: "person", first_name: "Alix", email: @member.email)
      Recording.compose!(bucket: project, creator: users(:one), parent: list,
        recordable: Participant.new(contact: contact, status: "registered", source: "form"), title: "Alix").recordable
    end
    @enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 10), ends_on: Date.new(2027, 1, 9),
      amount_cents: 100, source: "offered_activity", status: "paid", paid_at: Time.current, participant: activity_fee_participant)

    sign_in_portal
    get "/my/membership"
    assert_response :success
    assert_select "[data-testid=membership-card]"
    assert_select "[data-testid=membership-type]", text: I18n.t("my_semisto.membership.type_adherent")
    assert_select "[data-testid=membership-fee]", text: /Formation sol vivant/
    assert_select "[data-testid=membership-fee]", text: /1 € prélevé/
    assert_select "[data-testid=effectif-request-submit]"
  end

  test "la carte adhésion d'un effectif n'offre pas le bouton et nomme le statut" do
    @enrollment.change_type!("effectif", effective_on: Date.new(2026, 6, 1))
    sign_in_portal
    get "/my/membership"
    assert_select "[data-testid=membership-type]", text: I18n.t("my_semisto.membership.type_effectif")
    assert_select "[data-testid=effectif-request-submit]", count: 0
  end

  # ── Devenir effectif ────────────────────────────────────────────────────────
  test "la demande effectif : enregistrée + email demandeur + notification aux admins, datée de l'AG" do
    @hub.general_assemblies.create!(held_on: Date.new(2026, 9, 12), title: "AG 2026")
    admin_membership = @hub.memberships.find_by(role: "admin") ||
      @hub.memberships.create!(user: users(:one), role: "admin")

    sign_in_portal
    admins_count = @hub.memberships.where(role: "admin").count
    assert_difference -> { EffectifRequest.pending.count }, 1 do
      assert_enqueued_emails 1 + admins_count do
        post "/my/membership/full-member-request", params: { enrollment_id: @enrollment.id, motivation: "Je veux voter." }
      end
    end
    follow_redirect!
    assert_match "12", response.body # la date de l'AG apparaît dans le flash

    request = @enrollment.effectif_requests.pending.sole
    assert_equal "Je veux voter.", request.motivation

    get "/my/membership"
    assert_select "[data-testid=effectif-pending]"
    assert_select "[data-testid=effectif-request-submit]", count: 0
  end

  test "pas de double demande pending" do
    @enrollment.effectif_requests.create!(hub: @hub)
    sign_in_portal
    assert_no_difference -> { EffectifRequest.count } do
      assert_no_enqueued_emails do
        post "/my/membership/full-member-request", params: { enrollment_id: @enrollment.id }
      end
    end
  end

  test "en prise d'identité, la demande « devenir effectif » est refusée, comme en v2" do
    admin = users(:one)
    InterfaceGrant.create!(user: admin, interface: "contacto", hub: @hub)
    contact = @hub.contacts.create!(kind: "person", first_name: "Alix", last_name: "Adhérente", email: @member.email, member: @member)
    sign_in_as admin
    post switch_hub_path(@hub)
    post impersonate_contacto_contact_path(contact)
    token = Rack::Utils.parse_query(URI(response.location).query)["token"]
    get "/my/auth/verify", params: { token: token }
    get "/my/membership"
    assert_response :success

    assert_no_difference -> { EffectifRequest.count } do
      assert_no_enqueued_emails do
        post "/my/membership/full-member-request", params: { enrollment_id: @enrollment.id, motivation: "À sa place." }
      end
    end
    assert_redirected_to "/my/membership"
    follow_redirect!
    assert_match I18n.t("my_semisto.membership.impersonation_refused"), CGI.unescapeHTML(response.body)
  end

  test "l'enrollment d'un autre membre est introuvable" do
    autre = MemberEnrollment.create!(member: Member.create!(email: "autre@example.com", name: "Autre", locale: "fr"),
      hub: @hub, status: "active", joined_on: Date.current)
    sign_in_portal
    post "/my/membership/full-member-request", params: { enrollment_id: autre.id }
    assert_response :not_found
  end

  # ── Assemblées Générales : liste cliquable + fiche détaillée ────────────────
  test "un effectif voit les AG de ses périodes en liste cliquable, un adhérent rien" do
    @hub.general_assemblies.create!(held_on: Date.new(2026, 9, 12), title: "AG couverte")
    @hub.general_assemblies.create!(held_on: Date.new(2025, 6, 14), title: "AG hors période")

    @enrollment.change_type!("effectif", effective_on: Date.new(2026, 8, 1))
    sign_in_portal
    get "/my/membership"
    assert_select "[data-testid=assemblies-card]"
    assert_select "[data-testid=assembly-link]", count: 1
    assert_match "AG couverte", response.body
    assert_no_match "AG hors période", response.body

    # Redevenu adhérent AVANT l'AG couverte : la période effectif s'arrête avant → rien.
    @enrollment.change_type!("adherent", effective_on: Date.new(2026, 8, 15))
    get "/my/membership"
    assert_select "[data-testid=assemblies-card]", count: 0
  end

  test "la fiche d'une AG montre notes et documents (effectif)" do
    ag = @hub.general_assemblies.create!(held_on: Date.new(2026, 9, 12), title: "AG 2026", notes: "Ordre du jour…")
    ag.documents.attach(io: StringIO.new("PV"), filename: "pv-2026.txt", content_type: "text/plain")
    @enrollment.change_type!("effectif", effective_on: Date.new(2026, 8, 1))

    sign_in_portal
    get "/my/assemblies/#{ag.id}"
    assert_response :success
    assert_select "[data-testid=assembly-notes]", text: /Ordre du jour/
    assert_select "[data-testid=assembly-doc]", text: /pv-2026\.txt/
    assert_select "[data-testid=assembly-back]"
  end

  test "un adhérent ne peut pas ouvrir une AG (404)" do
    ag = @hub.general_assemblies.create!(held_on: Date.new(2026, 9, 12), title: "AG 2026")
    sign_in_portal # @enrollment est adhérent
    get "/my/assemblies/#{ag.id}"
    assert_response :not_found
  end

  test "un effectif ne peut pas ouvrir une AG hors de ses périodes (404)" do
    ag = @hub.general_assemblies.create!(held_on: Date.new(2025, 6, 14), title: "AG passée")
    @enrollment.change_type!("effectif", effective_on: Date.new(2026, 8, 1)) # effectif APRÈS l'AG
    sign_in_portal
    get "/my/assemblies/#{ag.id}"
    assert_response :not_found
  end

  # ── Administratio : décision sur les demandes ───────────────────────────────
  test "accepter une demande passe le membre effectif à la date de l'AG (journalisé)" do
    request = @enrollment.effectif_requests.create!(hub: @hub)
    sign_in_as users(:one)
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: users(:one), interface: "administratio", hub: @hub)

    get "/api/v1/my/administratif/membres" # le bandeau des demandes de l'écran React vient de l'API de la liste
    assert_includes response.parsed_body.dig("administratif_membres", "demandes").map { _1["id"] }, request.id

    assert_difference -> { @enrollment.membership_type_changes.count }, 1 do
      patch accept_administratio_effectif_request_path(request), params: { effective_on: "2026-09-12" }
    end
    assert_equal "effectif", @enrollment.reload.membership_type
    assert_equal Date.new(2026, 9, 12), @enrollment.effectif_since
    assert_equal "accepted", request.reload.status
  end

  test "décliner une demande laisse le membre adhérent" do
    request = @enrollment.effectif_requests.create!(hub: @hub)
    sign_in_as users(:one)
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: users(:one), interface: "administratio", hub: @hub)

    assert_no_difference -> { @enrollment.membership_type_changes.count } do
      patch decline_administratio_effectif_request_path(request)
    end
    assert_equal "adherent", @enrollment.reload.membership_type
    assert_equal "declined", request.reload.status
  end
  test "la page membre offre un bouton pour régler la cotisation en attente" do
    fee = @enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1),
      ends_on: Date.new(2026, 12, 31), amount_cents: 2000, source: "paid_online", status: "pending")
    payment = Payment.create!(payable: fee, amount_cents: 2000, kind: "full", status: "pending")

    sign_in_portal
    get "/my/membership"
    assert_response :success
    assert_select "a[data-testid=pay-fee][href*=?]", "/pay/#{payment.pay_token}"
  end

  test "pas de bouton payer si la cotisation est déjà en ordre" do
    @enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1),
      ends_on: Date.new(2026, 12, 31), amount_cents: 2000, source: "paid_online", status: "paid", paid_at: Time.current)
    sign_in_portal
    get "/my/membership"
    assert_select "[data-testid=pay-fee]", count: 0
  end
  test "la carte affiche « membre depuis » et « effectif depuis »" do
    # Adhésion cohérente : membre depuis 2023, effectif depuis 2024 (journal ordonné).
    m = Member.create!(email: "fondateur@example.com", name: "Fonda Teur", locale: "fr")
    e = MemberEnrollment.create!(member: m, hub: @hub, status: "active", joined_on: Date.new(2023, 3, 1))
    e.change_type!("effectif", effective_on: Date.new(2024, 6, 1))

    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(m) }
    get "/my/membership"
    assert_select "[data-testid=member-since]", text: /1 mars 2023/
    assert_select "[data-testid=effectif-since]", text: /1 juin 2024/
  end

  # 2026-10-27 (Michael) — « Mon adhésion » devient un onglet de « Mon profil ».
  test "l'adhésion est un onglet du profil" do
    sign_in_portal
    get "/my/profile"
    assert_select "[data-testid=profile-tab-profile][aria-current=page]"
    assert_select "[data-testid=profile-tab-membership][href=?]", "/membership"
    get "/my/membership"
    assert_response :success
    assert_select "h1", text: I18n.t("my_semisto.profile.title")
    assert_select "[data-testid=profile-tab-membership][aria-current=page]"
  end
end
