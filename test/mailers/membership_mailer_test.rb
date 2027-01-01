require "test_helper"

# Epic #355 (P2) — email de bienvenue d'un contact promu membre adhérent.
class MembershipMailerTest < ActionMailer::TestCase
  setup do
    travel_to Time.zone.local(2026, 12, 10, 12) # les pièces du décor sont datées de 2026
    @hub = hubs(:wallonie)
    @member = Member.create!(email: "bienvenue@example.com", name: "Léa Bienvenue", locale: "fr")
    @enrollment = MemberEnrollment.create!(member: @member, hub: @hub, status: "active", joined_on: Date.current)
    @enrollment.membership_fees.create!(hub: @hub, starts_on: Date.current, ends_on: Date.new(2026, 12, 31),
      amount_cents: 0, source: "offered_manual", status: "paid", paid_at: Time.current)
  end

  test "welcome : destinataire, sujet FR, adhésion offerte datée et lien My Semisto" do
    mail = MembershipMailer.welcome(@enrollment)

    assert_equal [ "bienvenue@example.com" ], mail.to
    assert_equal I18n.t("mailers.membership.welcome.subject"), mail.subject
    [ mail.text_part.decoded, mail.html_part.decoded ].each do |body|
      assert_match "Léa Bienvenue", body
      assert_match "31 décembre 2026", body
      assert_match "My Semisto", body
    end
  end

  test "welcome : membre sans email → aucun envoi" do
    @member.update_column(:email, "")
    mail = MembershipMailer.welcome(@enrollment.reload)
    assert_nil mail.message.to
  end
  # ── Adhésion en autonomie (2026-10-14) ───────────────────────────────────────
  test "welcome_paid : bienvenue, échéance de la cotisation payée et lien My Semisto" do
    fee = @enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2027, 1, 1), ends_on: Date.new(2027, 12, 31),
      amount_cents: 2000, source: "paid_online", status: "paid", paid_at: Time.current)
    mail = MembershipMailer.welcome_paid(fee)

    assert_equal [ "bienvenue@example.com" ], mail.to
    assert_equal I18n.t("mailers.membership.welcome_paid.subject"), mail.subject
    [ mail.text_part.decoded, mail.html_part.decoded ].each do |body|
      assert_match "Léa Bienvenue", body
      assert_match "31 décembre 2027", body
      assert_match "My Semisto", body
    end
  end

  # ── P4 — bienvenue via inscription Academy ──────────────────────────────────
  test "academy_welcome : nomme l'activité et la validité de l'adhésion" do
    hub = hubs(:wallonie)
    user = users(:one)
    project = Project.create!(hub: hub, name: "Formation greffe", kind: "academy", creator: user)
    list = project.install_tool!(kind: "participant_list", name: "Participants", creator: user).root_recording
    contact = hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Greffe", email: "greffe@example.com")
    participant = Recording.compose!(bucket: project, creator: user, parent: list,
      recordable: Participant.new(contact: contact, status: "registered", membership_opt_in: true), title: "Léa").recordable
    member = Member.for_email!(contact.email, name: contact.display_name)
    enrollment = MemberEnrollment.create!(member: member, hub: hub, status: "active", joined_on: Date.current)
    enrollment.membership_fees.create!(hub: hub, starts_on: Date.current, ends_on: Date.current + 1.year - 1.day,
      amount_cents: 100, source: "offered_activity", status: "paid", paid_at: Time.current, participant: participant)

    mail = MembershipMailer.academy_welcome(enrollment, participant)
    assert_equal [ "greffe@example.com" ], mail.to
    [ mail.text_part.decoded, mail.html_part.decoded ].each do |body|
      assert_match "Formation greffe", body
      assert_match "My Semisto", body
    end
  end
  # Retours Michael 2026-07-18 : logo en tête, valeur de la cotisation (soutien +
  # My Semisto), paiement Bancontact/carte/virement en ligne, plus d'invitation à
  # répondre pour un virement.
  test "renewal : logo, soutien, accès My Semisto, moyens de paiement en ligne" do
    fee = @enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1),
      ends_on: Date.new(2026, 12, 31), amount_cents: 2000, source: "paid_online", status: "pending")
    Payment.create!(payable: fee, amount_cents: 2000, kind: "full", status: "pending")

    mail = MembershipMailer.renewal(fee)
    html = mail.html_part.decoded
    assert_match "/semisto-logo-email.png", html, "logo Semisto en en-tête (layout)"
    assert_match "Bancontact", html
    assert_match "carte bancaire", html
    assert_match "virement", html
    [ html, mail.text_part.decoded ].each do |body|
      assert_match "soutiens concrètement Semisto", body, "explication de la valeur"
      assert_match "My Semisto", body
    end
    # plus d'invitation à répondre pour un virement (on paie via Stripe)
    assert_no_match(/Réponds simplement à cet email/, html)
  end

  # ISC-859 — l'email d'alerte disait « la demande attend dans Administratio >
  # Membres ». Un email part chez quelqu'un qui ne relira jamais l'écran : c'est
  # le pire endroit où laisser survivre un nom mort.
  test "effectif_request_admin_alert : la demande attend dans « Administratif › Membres »" do
    admin = users(:one)
    request = FullMemberRequest.create!(hub: @hub, member_enrollment: @enrollment,
      status: "pending", motivation: "Je veux m'engager")

    mail = MembershipMailer.full_member_request_admin_alert(request, admin)
    [ mail.html_part.decoded, mail.text_part.decoded ].each do |body|
      assert_match "Administratif › Membres", body
      assert_match "Voir la demande dans Administratif", body
      assert_no_match(/Administratio\b/, body)
    end
  end

  test "renewal : un membre effectif voit le droit de vote à l'AG" do
    @enrollment.change_type!("effectif", effective_on: Date.new(2026, 1, 1))
    fee = @enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1),
      ends_on: Date.new(2026, 12, 31), amount_cents: 6000, source: "paid_online", status: "pending")
    Payment.create!(payable: fee, amount_cents: 6000, kind: "full", status: "pending")

    mail = MembershipMailer.renewal(fee)
    assert_match "droit de vote", mail.html_part.decoded
  end

  # Rappel envoyé à la main, membre par membre (Administratio › Membres).
  test "reminder : rappelle la demande datée, le montant, le lien de paiement et « déjà payé par virement »" do
    fee = @enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1),
      ends_on: Date.new(2026, 12, 31), amount_cents: 2000, source: "paid_online", status: "pending",
      requested_at: Time.zone.local(2026, 9, 3, 10))
    payment = Payment.create!(payable: fee, amount_cents: 2000, kind: "full", status: "pending")

    mail = MembershipMailer.reminder(fee)
    assert_equal [ "bienvenue@example.com" ], mail.to
    assert_equal "Petit rappel : ta cotisation Semisto 2026", mail.subject
    [ mail.html_part.decoded, mail.text_part.decoded ].each do |body|
      assert_match "3 septembre", body, "la demande d'origine est datée"
      assert_match "20,00", body
      assert_match "/pay/#{payment.pay_token}", body
      assert_match "par virement", body
    end
  end

  test "reminder : sans demande envoyée, l'intro ne cite pas de date" do
    fee = @enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1),
      ends_on: Date.new(2026, 12, 31), amount_cents: 2000, source: "paid_online", status: "pending")
    Payment.create!(payable: fee, amount_cents: 2000, kind: "full", status: "pending")

    assert_match "n'est pas encore réglée", MembershipMailer.reminder(fee).text_part.decoded
  end

  # ── #413 — conversion des adhésions offertes ───────────────────────────────
  test "conversion_value : date de l'offre, lien My Semisto, aucun montant ni lien de paiement" do
    mail = MembershipMailer.conversion_value(@enrollment)
    assert_equal [ "bienvenue@example.com" ], mail.to
    assert_equal I18n.t("mailers.membership.conversion_value.subject"), mail.subject
    [ mail.text_part.decoded, mail.html_part.decoded ].each do |body|
      assert_match "Léa Bienvenue", body
      assert_match "31 décembre 2026", body
      assert_match "My Semisto", body
      assert_no_match "/pay/", body
      assert_no_match "€", body
    end
  end

  test "conversion_invitation : montant, lien de paiement et absence d'obligation" do
    MembershipFeeRate.create!(hub: @hub, membership_type: "adherent", amount_cents: 2000,
      valid_from: Date.new(2026, 1, 1), valid_until: Date.new(2028, 12, 31))
    fee = @enrollment.open_next_fee!(on: Date.new(2026, 10, 15))
    mail = MembershipMailer.conversion_invitation(fee)
    assert_equal [ "bienvenue@example.com" ], mail.to
    assert_equal I18n.t("mailers.membership.conversion_invitation.subject", year: 2027), mail.subject
    [ mail.text_part.decoded, mail.html_part.decoded ].each do |body|
      assert_match "/pay/#{fee.pending_payment.pay_token}", body
      assert_match "31 décembre 2026", body, "l'offre court jusqu'à la veille de la nouvelle période"
      assert_match "31 décembre 2027", body
      assert_match "Aucune obligation", body
    end
  end
end
