require "test_helper"

# Refonte, étape 6 — « PARTIRA TOUT SEUL ». Le bandeau annonce la prochaine date
# de chaque e-mail automatique, lue dans la règle du job : ce test prouve qu'il
# dit les mêmes dates que `AcademyLifecycleEmailsJob`, qu'il se tait quand rien
# ne partira, et qu'il respecte les réglages du type.
class AcademioUpcomingEmailsTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @type = @hub.training_types.create!(name: "Stage", color: "#22C55E")
    @activity = Project.create!(hub: @hub, name: "Taille douce", kind: "academy", creator: @user, training_type: @type)
    @today = Date.new(2026, 10, 16)
    @class_session = ScheduleEntry.new(starts_at: Time.zone.local(2026, 11, 7, 9), ends_at: Time.zone.local(2026, 11, 7, 17))
    @contact = Contact.create!(hub: @hub, kind: "person", first_name: "Léa", last_name: "Martin")
  end

  def participant(status: "confirmed", payments: [])
    pa = Participant.new(contact: @contact, status: status, source: "manual")
    pa.payments.target.concat(payments)
    pa
  end

  def items(participants, sessions: [ @class_session ])
    Academio::UpcomingEmails.for(@activity, sessions: sessions, participants: participants, today: @today)
                            .to_h { |i| [ i.kind, i.date ] }
  end

  test "le rappel J-7 et la demande de retour du lendemain, aux dates du job" do
    got = items([ participant ])
    assert_equal AcademyLifecycleEmailsJob.reminder_date_for(@class_session), got["reminder"]
    assert_equal Date.new(2026, 10, 31), got["reminder"]
    assert_equal Date.new(2026, 11, 8), got["feedback"]
    assert_nil got["balance"], "personne ne doit d'argent : pas de relance de solde annoncée"
  end

  test "la relance de solde ne s'annonce que si un paiement est en attente" do
    got = items([ participant(payments: [ Payment.new(status: "pending", amount_cents: 10000) ]) ])
    assert_equal Date.new(2026, 10, 31), got["balance"]
  end

  test "sans inscrit·e, rien ne partira" do
    assert_empty items([])
    assert_empty items([ participant(status: "cancelled") ])
  end

  test "une date déjà passée ne s'annonce pas, et le réglage du type est respecté" do
    near = ScheduleEntry.new(starts_at: Time.zone.local(2026, 10, 18, 9))
    got = items([ participant ], sessions: [ near ])
    assert_nil got["reminder"], "J-7 d'une séance dans deux jours est déjà passé"
    assert_equal Date.new(2026, 10, 19), got["feedback"]

    @type.update!(email_settings: { "feedback" => false })
    assert_nil items([ participant ], sessions: [ near ])["feedback"]
  end

  test "une session annulée n'annonce rien" do
    @activity.update!(academy_status: "cancelled")
    assert_empty items([ participant ])
  end
end
