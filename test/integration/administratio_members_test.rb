require "test_helper"

# Epic #355 (P2) — Administratio « Membres » : liste + filtres, changement de type
# journalisé, ajout manuel, promotion de contacts (unitaire/masse + email), création
# du compte utilisateur Terranova, et isolation hub.
class AdministratioMembersTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  # ── Liste + filtres ────────────────────────────────────────────────────────
  test "la liste des membres rend l'en-tête, les colonnes et les adhésions du hub" do
    get administratio_members_path
    assert_response :success
    assert_select "h1", text: I18n.t("administratio.members.title")
    assert_select "[data-testid=members-table]"
    assert_select "[data-testid=member-row]", count: @hub.member_enrollments.count
    assert_select "[data-testid=administratio-tab-members][aria-current=page]"
  end

  test "filtre par type d'adhésion" do
    effectif = MemberEnrollment.create!(member: Member.create!(email: "effectif@example.com", name: "Ana", locale: "fr"),
      hub: @hub, status: "active", membership_type: "effectif", joined_on: Date.current)

    get administratio_members_path(membership_type: "effectif")
    assert_response :success
    assert_select "[data-testid=member-row]", count: 1
    assert_match effectif.member.email, response.body
  end

  test "filtre par statut de cotisation" do
    en_ordre = MemberEnrollment.create!(member: Member.create!(email: "paye@example.com", name: "Bo", locale: "fr"),
      hub: @hub, status: "active", joined_on: Date.current)
    en_ordre.membership_fees.create!(hub: @hub, starts_on: Date.current, ends_on: Date.current + 1.year,
      amount_cents: 2000, source: "paid_online", status: "paid", paid_at: Time.current)

    get administratio_members_path(fee_status: "current")
    assert_response :success
    assert_select "[data-testid=member-row]", count: 1
    assert_match "paye@example.com", response.body

    get administratio_members_path(fee_status: "none")
    assert_no_match "paye@example.com", response.body
  end

  # ── Changer le type ────────────────────────────────────────────────────────
  test "changer le type journalise la transition à la date effective" do
    enrollment = member_enrollments(:one_wallonie)

    get edit_type_administratio_member_path(enrollment)
    assert_response :success

    assert_difference -> { enrollment.membership_type_changes.count }, 1 do
      patch change_type_administratio_member_path(enrollment), params: {
        member_enrollment: { membership_type: "effectif", effective_on: "2026-06-15" }
      }
    end
    assert_redirected_to administratio_members_path
    assert_equal "effectif", enrollment.reload.membership_type
    assert_equal Date.new(2026, 6, 15), enrollment.membership_type_changes.order(:effective_on, :id).last.effective_on
  end

  # ── Ajout manuel ───────────────────────────────────────────────────────────
  test "ajouter un membre crée le Member global et l'adhésion dans le hub" do
    assert_difference -> { @hub.member_enrollments.count }, 1 do
      post administratio_members_path, params: {
        member: { name: "Luce Nouvelle", email: "Luce@Example.com " },
        member_enrollment: { membership_type: "adherent", joined_on: Date.current.to_s }
      }
    end
    member = Member.find_by(email: "luce@example.com")
    assert member.present?, "l'email est normalisé et le Member créé"
    assert_equal "Luce Nouvelle", member.name
  end

  test "ajouter un membre déjà enrollé rend l'erreur sans doublon" do
    existing = member_enrollments(:one_wallonie)
    assert_no_difference -> { @hub.member_enrollments.count } do
      post administratio_members_path, params: {
        member: { name: existing.member.name, email: existing.member.email },
        member_enrollment: { membership_type: "adherent", joined_on: Date.current.to_s }
      }
    end
    assert_response :unprocessable_entity
  end

  # ── Promotion de contacts ──────────────────────────────────────────────────
  test "from_contacts liste les contacts avec email non encore membres" do
    promotable = @hub.contacts.create!(first_name: "Rita", last_name: "Contact", email: "rita@example.com")
    @hub.contacts.create!(first_name: "Sans", last_name: "Email")
    deja_membre = @hub.contacts.create!(first_name: "Deja", last_name: "Membre", email: members(:one_member).email)

    get from_contacts_administratio_members_path
    assert_response :success

    # #1257 — L'ORACLE EST LA TABLE, PLUS LE CORPS ENTIER. Depuis que la My Bar
    # est rendue sur les lentilles, le menu du compte porte l'identité de la
    # personne connectée — et `users(:one)` n'a pas de nom, donc `display_name`
    # retombe sur son e-mail, qui est précisément `members(:one_member).email`.
    # Chercher cet e-mail dans TOUTE la page ne disait donc plus rien sur la
    # liste des contacts promouvables : le test aurait rougi pour un chrome, pas
    # pour la règle qu'il défend. La règle, elle, ne bouge pas d'un pouce.
    table = css_select("[data-testid=contacts-table]").first.to_s
    assert_match promotable.email, table
    assert_no_match deja_membre.email.to_s, table
  end

  test "promotion en masse : adhésions + cotisations offertes + emails de bienvenue" do
    c1 = @hub.contacts.create!(first_name: "Rita", last_name: "Un", email: "rita@example.com")
    c2 = @hub.contacts.create!(first_name: "Sam", last_name: "Deux", email: "sam@example.com")

    assert_difference -> { @hub.member_enrollments.count }, 2 do
      assert_enqueued_emails 2 do
        post promote_contacts_administratio_members_path, params: { contact_ids: [ c1.id, c2.id ], send_welcome: "1" }
      end
    end
    assert_redirected_to administratio_members_path

    member = Member.find_by(email: "rita@example.com")
    assert member.asbl_member?, "l'accès My Semisto annoncé par l'email est réel (gate = adhésion)"
    assert_equal member.id, c1.reload.member_id, "lien CRM contact→membre posé"

    enrollment = member.member_enrollments.find_by(hub: @hub)
    assert_equal "adherent", enrollment.membership_type
    fee = enrollment.membership_fees.sole
    assert_equal [ "offered_manual", "paid", 0, Date.new(2026, 12, 31) ],
      [ fee.source, fee.status, fee.amount_cents, fee.ends_on ]
    assert_equal :offered, enrollment.fee_status
  end

  test "promotion sans case bienvenue n'envoie aucun email" do
    contact = @hub.contacts.create!(first_name: "Léo", last_name: "Trois", email: "leo@example.com")
    assert_no_enqueued_emails do
      post promote_contacts_administratio_members_path, params: { contact_ids: [ contact.id ] }
    end
    assert Member.find_by(email: "leo@example.com").member_enrollments.exists?(hub: @hub)
  end

  test "promotion sans sélection revient avec une alerte" do
    assert_no_difference -> { @hub.member_enrollments.count } do
      post promote_contacts_administratio_members_path, params: { contact_ids: [] }
    end
    assert_redirected_to from_contacts_administratio_members_path
  end

  # ── Compte utilisateur ─────────────────────────────────────────────────────
  # ISC-614 — gelé HORS période calme : pendant elle, ce mail se tait, le compte
  # se créant quand même (comportement épinglé par quiet_email_period_test).
  test "créer le compte utilisateur : User + Membership + email de connexion" do
    travel_to Date.new(2026, 9, 5) do
      member = Member.create!(email: "sanscompte@example.com", name: "Sans Compte", locale: "fr")
      enrollment = MemberEnrollment.create!(member: member, hub: @hub, status: "active", joined_on: Date.current)

      assert_difference -> { User.count }, 1 do
        assert_enqueued_emails 1 do
          post create_user_account_administratio_member_path(enrollment)
        end
      end
      user = member.reload.user
      assert user.present?
      assert @hub.memberships.exists?(user: user), "accès au hub créé"
      assert_equal "member", @hub.memberships.find_by(user: user).role
    end
  end

  test "créer le compte d'un membre qui en a déjà un est refusé" do
    enrollment = member_enrollments(:one_wallonie) # member lié à users(:one)
    assert_no_difference -> { User.count } do
      post create_user_account_administratio_member_path(enrollment)
    end
    assert_redirected_to administratio_members_path
    assert flash[:alert].present?
  end

  # ── Isolation hub ──────────────────────────────────────────────────────────
  test "une adhésion d'un autre hub est introuvable (404)" do
    other = member_enrollments(:one_catalunya)
    get edit_type_administratio_member_path(other)
    assert_response :not_found
  end

  test "sans grant administratio l'accès est refusé" do
    InterfaceGrant.where(user: @user, interface: "administratio", hub: @hub).delete_all
    get administratio_members_path
    assert_response :redirect
  end
  # ── P3 — campagne 2026, marquage manuel ────────────────────────────────────
  test "campagne 2026 : cotisation + email pour les pas-en-ordre, idempotente" do
    MembershipFeeRate.create!(hub: @hub, membership_type: "adherent", amount_cents: 2000,
      valid_from: Date.new(2026, 1, 1), valid_until: Date.new(2027, 12, 31))
    jamais = MemberEnrollment.create!(member: Member.create!(email: "jamais@example.com", name: "Ja Mais", locale: "fr"),
      hub: @hub, status: "active", joined_on: Date.current)
    en_ordre = MemberEnrollment.create!(member: Member.create!(email: "enordre@example.com", name: "En Ordre", locale: "fr"),
      hub: @hub, status: "active", joined_on: Date.current)
    en_ordre.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
      amount_cents: 2000, source: "paid_online", status: "paid", paid_at: Time.current)

    # fixtures sans email de cotisation : one_wallonie + two_wallonie + jamais = 3 pas-en-ordre
    expected = @hub.member_enrollments.count - 1 # tous sauf `en_ordre`
    assert_difference -> { MembershipFee.pending.count }, expected do
      assert_enqueued_emails expected do
        post fee_campaign_administratio_members_path
      end
    end
    fee = jamais.membership_fees.pending.sole
    assert_equal Date.new(2026, 1, 1), fee.starts_on
    assert_equal Date.new(2026, 12, 31), fee.ends_on
    assert fee.payments.sole.pay_token.present?

    # Relance : aucun doublon.
    assert_no_difference -> { MembershipFee.count } do
      assert_no_enqueued_emails { post fee_campaign_administratio_members_path }
    end
  end

  test "marquer une cotisation payée : paid_manual daté + email de confirmation" do
    enrollment = MemberEnrollment.create!(member: Member.create!(email: "virement@example.com", name: "Vire Ment", locale: "fr"),
      hub: @hub, status: "active", joined_on: Date.current)
    fee = enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
      amount_cents: 2000, source: "paid_online", status: "pending")

    get edit_fee_administratio_member_path(enrollment)
    assert_response :success

    assert_enqueued_emails 1 do
      patch mark_fee_paid_administratio_member_path(enrollment), params: { membership_fee: { paid_on: "2026-07-10" } }
    end
    fee.reload
    assert fee.paid?
    assert_equal "paid_manual", fee.source
    assert_equal Date.new(2026, 7, 10), fee.paid_at.to_date
  end

  test "marquer payée sans cotisation en attente → alerte" do
    enrollment = member_enrollments(:one_wallonie)
    get edit_fee_administratio_member_path(enrollment)
    assert_redirected_to administratio_members_path
    assert flash[:alert].present?
  end

  test "cotisation créée non envoyée : badge À régler, PAS de « demande envoyée »" do
    enrollment = MemberEnrollment.create!(member: Member.create!(email: "attente@example.com", name: "At Tente", locale: "fr"),
      hub: @hub, status: "active", joined_on: Date.current)
    enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
      amount_cents: 2000, source: "paid_online", status: "pending") # requested_at nil : rien n'a été envoyé

    get administratio_members_path
    assert_response :success
    assert_select "[data-testid=member-fee-status]", text: I18n.t("administratio.members.fee_status_label.pending")
    assert_select "[data-testid=fee-requested-on]", count: 0 # aucun email envoyé → pas de « demande envoyée »
    # 2026-11-01 : les gestes vivent dans la fiche (panneau latéral).
    get administratio_member_path(enrollment), headers: { "Turbo-Frame" => "document_modal" }
    assert_select "[data-testid=mark-fee-paid]"
  end

  test "la demande envoyée (requested_at posé) s'affiche datée" do
    enrollment = MemberEnrollment.create!(member: Member.create!(email: "envoye@example.com", name: "En Voye", locale: "fr"),
      hub: @hub, status: "active", joined_on: Date.current)
    enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
      amount_cents: 2000, source: "paid_online", status: "pending", requested_at: Time.zone.local(2026, 7, 18, 10))

    get administratio_members_path
    assert_response :success
    assert_select "[data-testid=fee-requested-on]"
  end

  test "la campagne pose requested_at sur les cotisations créées" do
    MembershipFeeRate.create!(hub: @hub, membership_type: "adherent", amount_cents: 2000,
      valid_from: Date.new(2026, 1, 1), valid_until: Date.new(2027, 12, 31))
    enrollment = MemberEnrollment.create!(member: Member.create!(email: "campagne@example.com", name: "Cam Pagne", locale: "fr"),
      hub: @hub, status: "active", joined_on: Date.current)

    post fee_campaign_administratio_members_path
    fee = enrollment.membership_fees.pending.sole
    assert_not_nil fee.requested_at, "la campagne envoie l'email ET marque la demande comme envoyée"
  end

  # ── Rappel de cotisation, membre par membre ────────────────────────────────
  test "rappel : bouton sur un membre à régler, e-mail mis en file, date affichée, filtre gardé" do
    enrollment = MemberEnrollment.create!(member: Member.create!(email: "rappel@example.com", name: "Ra Ppel", locale: "fr"),
      hub: @hub, status: "active", joined_on: Date.current)
    fee = enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
      amount_cents: 2000, source: "paid_online", status: "pending", requested_at: 1.month.ago)

    get administratio_members_path(fee_status: "pending")
    assert_select "[data-testid=fee-reminded-on]", count: 0
    get administratio_member_path(enrollment), headers: { "Turbo-Frame" => "document_modal" }
    assert_select "[data-testid=send-fee-reminder]"

    assert_enqueued_email_with MembershipMailer, :reminder, args: [ fee ] do
      post send_fee_reminder_administratio_member_path(enrollment), params: { fee_status: "pending" }
    end
    assert_redirected_to administratio_members_path(fee_status: "pending")
    assert_equal "Rappel envoyé à rappel@example.com.", flash[:notice]
    assert fee.reload.reminded_at.present?
    assert_equal 1, fee.payments.where(status: "pending").count, "le lien de paiement manquant est créé"

    follow_redirect!
    assert_select "[data-testid=fee-reminded-on]"
    get administratio_member_path(enrollment), headers: { "Turbo-Frame" => "document_modal" }
    # Un second rappel reste possible, mais la confirmation dit qu'un rappel est déjà parti.
    assert_select "form[data-turbo-confirm*='déjà été envoyé'] [data-testid=send-fee-reminder]"

    assert_enqueued_emails 1 do
      post send_fee_reminder_administratio_member_path(enrollment)
    end
    assert_equal 1, fee.payments.count, "le même lien de paiement est réutilisé"
  end

  test "rappel : rien à régler → alerte, aucun e-mail, pas de bouton" do
    enrollment = member_enrollments(:one_wallonie)
    get administratio_member_path(enrollment), headers: { "Turbo-Frame" => "document_modal" }
    assert_response :success
    assert_select "[data-testid=send-fee-reminder]", count: 0

    assert_no_enqueued_emails do
      post send_fee_reminder_administratio_member_path(enrollment)
    end
    assert_redirected_to administratio_members_path
    assert flash[:alert].present?
  end

  # ── #413 — conversion des adhésions offertes (deux gestes manuels) ─────────
  test "conversion : email de valeur puis invitation après 7 jours, jamais pour une couverture payée" do
    MembershipFeeRate.create!(hub: @hub, membership_type: "adherent", amount_cents: 2000,
      valid_from: Date.new(2026, 1, 1), valid_until: Date.new(2028, 12, 31))
    offered = MemberEnrollment.create!(member: Member.create!(email: "offert@example.com", name: "Of Fert", locale: "fr"),
      hub: @hub, status: "active", joined_on: Date.current)
    offered.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
      amount_cents: 0, source: "offered_manual", status: "paid", paid_at: Time.current)

    get administratio_members_path
    assert_select "[data-testid=conversion-value]"
    assert_select "[data-testid=conversion-invitations]"

    expected = OfferedMembershipConversion.new(@hub).value_pending.size
    assert_operator expected, :>=, 1
    assert_no_difference -> { MembershipFee.count } do
      assert_enqueued_emails expected do
        post conversion_value_emails_administratio_members_path
      end
    end
    assert_not_nil offered.reload.conversion_value_sent_at

    # Le jour même : l'invitation n'est pas encore prête.
    assert_no_difference -> { MembershipFee.count } do
      post conversion_invitations_administratio_members_path
    end

    travel 8.days do
      assert_difference -> { offered.membership_fees.pending.count }, 1 do
        post conversion_invitations_administratio_members_path
      end
    end
    assert_not_nil offered.reload.conversion_invited_at
  end
end
