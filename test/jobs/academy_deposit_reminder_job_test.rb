require "test_helper"

# #1077 — LA RELANCE D'UN ACOMPTE LAISSÉ EN ATTENTE, à J+7 puis J+21.
#
# Le formulaire public crée l'inscription AVANT le paiement. Valère Svensson s'est
# inscrit le 22 juillet 2026, acompte 100 € en virement, session Stripe restée
# « Incomplete » : six semaines sans que rien ne parte. La seule relance existante
# était celle du SOLDE, à J-7 avant la séance — mars 2027.
#
# La fenêtre est un JOUR EXACT : un seuil « au moins 7 jours » ferait partir, au
# premier passage du job en prod, une salve vers toutes les inscriptions impayées
# depuis des mois. C'est ce que ce banc épingle en premier.
class AcademyDepositReminderJobTest < ActiveJob::TestCase
  include ActionMailer::TestHelper

  J0 = Time.zone.local(2026, 7, 22, 10, 0)

  setup do
    @hub = hubs(:wallonie)
    @user = @hub.users.first
    @type = @hub.training_types.create!(name: "Semaine Focus")
    @activity = Project.create!(hub: @hub, name: "Focus sur mon jardin-forêt 03/2027", kind: "academy",
      registration_mode: "open", academy_status: "confirmed", creator: @user, training_type: @type)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @schedule = @activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    @cat = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: ParticipantCategory.new(label: "Participation", price_cents: 98_000, deposit_cents: 10_000)).recordable
    # La séance est LOIN (mars 2027) : c'est justement le cas où la relance de solde
    # J-7 n'arrive à temps pour rien.
    seance(Time.zone.local(2027, 3, 16, 9, 0))

    @valère = inscrire("Valère", "valere@example.com")
    @paiement = travel_to(J0) { @valère.payments.create!(amount_cents: 10_000, status: "pending", kind: "deposit") }
  end

  # ── LA FENÊTRE ─────────────────────────────────────────────────────────────

  test "rien à J+6, un envoi à J+7, rien à J+8" do
    assert_no_enqueued_emails { jouer(J0 + 6.days) }
    assert_enqueued_emails(1) { jouer(J0 + 7.days) }
    assert_no_enqueued_emails { jouer(J0 + 8.days) }
  end

  test "un second envoi à J+21, et plus rien à J+22" do
    jouer(J0 + 7.days)
    assert_enqueued_emails(1) { jouer(J0 + 21.days) }
    assert_no_enqueued_emails { jouer(J0 + 22.days) }
  end

  test "rejouer le job le même jour n'envoie pas deux fois" do
    assert_enqueued_emails(1) { jouer(J0 + 7.days) }
    assert_no_enqueued_emails { jouer(J0 + 7.days) }
    assert_no_enqueued_emails { jouer(J0 + 7.days) }
  end

  test "les deux échéances laissent DEUX traces distinctes au journal" do
    jouer(J0 + 7.days)
    jouer(J0 + 21.days)

    assert_equal %w[deposit_reminder_d21 deposit_reminder_d7],
      AcademyEmailDelivery.where(participant: @valère).pluck(:kind).sort
  end

  # LE PIÈGE DE LA MISE EN PRODUCTION : une inscription impayée depuis des mois ne
  # doit RIEN recevoir au premier passage du job.
  test "une inscription impayée depuis six mois ne reçoit pas de salve rétroactive" do
    assert_no_enqueued_emails { jouer(J0 + 6.months) }
  end

  # ── LES EXCLUSIONS ─────────────────────────────────────────────────────────

  test "un participant annulé n'est pas relancé" do
    @valère.update!(status: "cancelled")
    assert_no_enqueued_emails { jouer(J0 + 7.days) }
  end

  test "un acompte déjà encaissé ferme la relance" do
    @valère.payments.create!(amount_cents: 10_000, status: "paid", kind: "deposit", paid_at: J0 + 1.day)
    assert_no_enqueued_emails { jouer(J0 + 7.days) }
  end

  test "l'accompagnant·e d'un pack, dont la place est payée par l'autre, n'est jamais relancé·e" do
    pack = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: TrainingPack.new(name: "Pack duo", price_cents: 170_000)).recordable
    pack.training_pack_items.create!(participant_category: @cat, quantity: 2)
    patricia = inscrire("Patricia", "patricia@example.com", pack_seat: true)
    patricia.registration_packs.create!(training_pack: pack, quantity: 1)
    olivier = inscrire("Octave", "olivier@example.com", companion_of: patricia)
    # Un paiement en attente posé par erreur sur l'accompagnant·e ne le rend pas débiteur.
    travel_to(J0) { olivier.payments.create!(amount_cents: 98_000, status: "pending", kind: "deposit") }
    @valère.update!(status: "cancelled") # on isole le cas

    assert_no_enqueued_emails { jouer(J0 + 7.days) }
  end

  test "le type d'activité peut fermer cette relance" do
    @type.update!(email_settings: @type.email_settings.merge("deposit_reminder" => false))
    assert_no_enqueued_emails { jouer(J0 + 7.days) }
  end

  test "une séance dans 5 jours : la relance de solde J-7 prend le relais" do
    Recording.where(recordable_type: "ScheduleEntry", bucket_id: @activity.id).find_each { |r| r.update!(status: "trashed") }
    seance(J0 + 12.days) # J+7 = J0+7 ; la séance est alors à 5 jours

    assert_no_enqueued_emails { jouer(J0 + 7.days) }
  end

  test "une activité annulée ne relance rien" do
    @activity.update!(academy_status: "cancelled")
    assert_no_enqueued_emails { jouer(J0 + 7.days) }
  end

  # ── LE MAIL ────────────────────────────────────────────────────────────────

  test "le mail dit le montant, la formation, le lien de paiement et le virement" do
    mail = travel_to(J0 + 7.days) { AcademyMailer.deposit_reminder(@paiement) }
    text = mail.text_part.decoded

    assert_equal "Ton inscription n'est pas encore confirmée : Focus sur mon jardin-forêt 03/2027", mail.subject
    assert_includes text, "100,00 €"
    assert_includes text, "Focus sur mon jardin-forêt 03/2027"
    assert_includes text, "/pay/#{@paiement.pay_token}"
    assert_includes text, "virement bancaire"
    assert_includes text, "Réponds simplement à cet e-mail"
    # Le bouton, dans le HTML : l'apostrophe y est échappée (`&#39;`) — comparer la
    # chaîne brute ferait passer un test qui ne regarde pas le bon rendu.
    assert_includes mail.html_part.decoded, "Régler l&#39;acompte"
  end

  test "un paiement encaissé entre-temps ne produit plus de mail du tout" do
    @paiement.update!(status: "paid", paid_at: Time.current)
    assert_nil AcademyMailer.deposit_reminder(@paiement).message.to
  end

  private

  def jouer(instant) = travel_to(instant) { AcademyLifecycleEmailsJob.perform_now }

  def seance(starts_at)
    Recording.compose!(bucket: @activity, creator: @user, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: starts_at + 8.hours)).recordable
  end

  def inscrire(first_name, email, pack_seat: false, companion_of: nil)
    contact = @hub.contacts.create!(kind: "person", first_name: first_name, email: email)
    participant = Participant.new(contact: contact, participant_category: @cat, status: "registered",
                                  source: "form", pack_seat: pack_seat, companion_of_participant: companion_of)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                       recordable: participant, title: contact.display_name)
    participant
  end
end
