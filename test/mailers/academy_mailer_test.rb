require "test_helper"

# Academio (emails automatiques) — l'email de confirmation d'inscription.
class AcademyMailerTest < ActionMailer::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = @hub.users.first
    @activity = Project.create!(hub: @hub, name: "Atelier greffe", kind: "academy",
      registration_mode: "open", academy_status: "planned", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @cat = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: ParticipantCategory.new(label: "Adulte", price_cents: 9000)).recordable
    @contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin", email: "lea@example.com")
    @participant = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: Participant.new(contact: @contact, participant_category: @cat, status: "registered", source: "form")).recordable
  end

  test "la confirmation cible le contact et récapitule l'activité" do
    mail = AcademyMailer.registration_confirmation(@participant)
    assert_equal [ "lea@example.com" ], mail.to
    assert_match "Atelier greffe", mail.subject
    body = mail.body.encoded
    assert_match "Atelier greffe", body
    assert_match "Adulte", body
  end

  # #1176 (ISC-1104) — CONTRE-ÉPREUVE. Un e-mail qui écrit « Bonjour Arnaud
  # GIRARDIN » crie : ce qui SORT de l'application porte la casse civile. Ce test
  # redevient ROUGE si le gabarit repasse à `display_name` — c'est exactement le
  # défaut qu'on cherche à rendre impossible.
  test "ISC-1104 — le courriel d'inscription salue en casse civile, jamais en capitales" do
    @contact.update!(first_name: "Arnaud", last_name: "Girardin")
    mail = AcademyMailer.registration_confirmation(@participant)
    corps = mail.text_part.decoded

    assert_match "Arnaud Girardin", corps
    assert_no_match(/GIRARDIN/, corps, "les capitales sont un rendu d'écran, pas un contenu d'e-mail")
  end

  # 2026-12-22 : « On te recontacte pour le paiement » était faux pour un virement
  # Stripe. La phrase suit le moyen choisi et donne le lien de paiement.
  test "virement choisi : l'e-mail dit où trouver l'IBAN et donne le lien de paiement" do
    ENV["STRIPE_SECRET_KEY"] = "sk_test_x"
    ENV["STRIPE_PUBLISHABLE_KEY"] = "pk_test_x"
    @participant.update!(form_data: { "payment_method" => "transfer", "payment_type" => "full" })
    payment = @participant.payments.create!(amount_cents: 9000, kind: "full", status: "pending")
    corps = AcademyMailer.registration_confirmation(@participant).text_part.decoded
    assert_match "par virement bancaire", corps
    assert_match "IBAN", corps
    assert_match "/pay/#{payment.pay_token}", corps
    assert_no_match(/On te recontacte/, corps)
  ensure
    ENV.delete("STRIPE_SECRET_KEY")
    ENV.delete("STRIPE_PUBLISHABLE_KEY")
  end

  test "carte choisie : le lien sert si le paiement n'a pas abouti" do
    ENV["STRIPE_SECRET_KEY"] = "sk_test_x"
    ENV["STRIPE_PUBLISHABLE_KEY"] = "pk_test_x"
    @participant.update!(form_data: { "payment_method" => "card" })
    @participant.payments.create!(amount_cents: 9000, kind: "full", status: "pending")
    html = AcademyMailer.registration_confirmation(@participant).html_part.decoded
    assert_match "n&#39;a pas abouti", html
    assert_match "Ouvrir ma page de paiement", html
  ensure
    ENV.delete("STRIPE_SECRET_KEY")
    ENV.delete("STRIPE_PUBLISHABLE_KEY")
  end

  test "tout est payé : l'e-mail le dit et ne réclame plus rien" do
    @participant.update!(form_data: { "payment_method" => "card" })
    @participant.payments.create!(amount_cents: 9000, kind: "full", status: "paid", paid_at: Time.current)
    mail = AcademyMailer.registration_confirmation(@participant)
    [ mail.text_part.decoded, CGI.unescapeHTML(mail.html_part.decoded) ].each do |corps|
      assert_match(/Payé : 90/, corps)
      assert_match "tu n'as plus rien à régler", corps
      assert_no_match(/Reste à régler|Montant total|pas abouti|Ouvrir ma page de paiement/, corps)
    end
  end

  test "acompte payé : l'e-mail distingue ce qui est payé du solde" do
    @participant.payments.create!(amount_cents: 3000, kind: "deposit", status: "paid", paid_at: Time.current)
    corps = AcademyMailer.registration_confirmation(@participant).text_part.decoded
    assert_match(/Déjà payé : 30/, corps)
    assert_match(/Solde restant : 60/, corps)
    assert_no_match(/plus rien à régler/, corps)
  end

  test "sans Stripe, on garde « on te recontacte »" do
    @participant.payments.create!(amount_cents: 9000, kind: "full", status: "pending")
    assert_match "On te recontacte", AcademyMailer.registration_confirmation(@participant).text_part.decoded
  end

  test "sans e-mail de contact, aucun message n'est produit" do
    @contact.update!(email: "")
    mail = AcademyMailer.registration_confirmation(@participant)
    assert_nil mail.message.to # mail() non appelé → message vide
  end

  test "le rappel de séance rend la logistique" do
    session = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: ScheduleEntry.new(starts_at: 7.days.from_now, meeting_point: "Parking, 9h", packing_list: [ "Bottes" ],
                                    day_program: "<p>9h30 accueil, 10h atelier greffe</p>")).recordable
    mail = AcademyMailer.session_reminder(@participant, session)
    assert_equal [ "lea@example.com" ], mail.to
    body = mail.body.encoded
    assert_match "Parking, 9h", body
    assert_match "Bottes", body
    assert_match "Déroulé de la journée", mail.html_part.decoded
    assert_match "9h30 accueil, 10h atelier greffe", mail.text_part.decoded
  end

  test "la relance de solde affiche le montant restant" do
    @participant.payments.create!(amount_cents: 4500, status: "pending", kind: "balance")
    mail = AcademyMailer.balance_reminder(@participant)
    assert_match "45", mail.body.encoded
  end

  test "le lien de paiement cible le contact et contient l'URL /pay" do
    payment = @participant.payments.create!(amount_cents: 9000, status: "pending", kind: "full")
    mail = AcademyMailer.payment_link(payment)
    assert_equal [ "lea@example.com" ], mail.to
    assert_match "Atelier greffe", mail.subject
    body = mail.body.encoded
    assert_match "/pay/#{payment.pay_token}", body
    assert_match "90", body # montant 90,00 €
  end

  test "aucun lien de paiement si le paiement n'est pas payable" do
    payment = @participant.payments.create!(amount_cents: 9000, status: "paid", kind: "full")
    mail = AcademyMailer.payment_link(payment)
    assert_nil mail.message.to
  end

  # ── ISC-281 — lien one-click My Semisto (21 j) dans les emails Academio ──────
  test "la confirmation embarque un lien one-click My Semisto vers l'activité" do
    # Epic #355 P6 — le bloc portail ne s'affiche que si le membre est membre de l'ASBL (adhésion).
    m = Member.for_email!("lea@example.com")
    MemberEnrollment.find_or_create_by!(member: m, hub: hubs(:wallonie)) { |e| e.status = "active" }
    text = AcademyMailer.registration_confirmation(@participant).text_part.decoded
    assert_match "/auth/verify?", text
    assert_match "token=", text
    assert_match "redirect=%2Facademy%2F#{@activity.id}", text
    assert_match I18n.t("mailers.academy.my_semisto.button"), text
    # Le membre est résolu/créé depuis le contact (lea n'avait pas de membre).
    assert Member.exists?(email: "lea@example.com"), "un Member doit être créé par email"
  end

  test "le rappel de séance embarque aussi le lien one-click My Semisto" do
    m = Member.for_email!("lea@example.com") # P6 — gate = adhésion ASBL
    MemberEnrollment.find_or_create_by!(member: m, hub: hubs(:wallonie)) { |e| e.status = "active" }
    session = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: ScheduleEntry.new(starts_at: 7.days.from_now)).recordable
    text = AcademyMailer.session_reminder(@participant, session).text_part.decoded
    assert_match "/auth/verify?", text
    assert_match "token=", text
    assert_match "redirect=%2Facademy%2F#{@activity.id}", text
  end

  test "le lien one-click réutilise le membre déjà relié au contact" do
    @contact.update!(member: members(:one_member))
    assert_no_difference -> { Member.count } do
      AcademyMailer.registration_confirmation(@participant).body.encoded
    end
  end

  test "la demande de feedback se rend" do
    session = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: ScheduleEntry.new(starts_at: 1.day.ago)).recordable
    mail = AcademyMailer.feedback_request(@participant, session)
    assert_equal [ "lea@example.com" ], mail.to
    assert_match "Atelier greffe", mail.body.encoded
  end
end
