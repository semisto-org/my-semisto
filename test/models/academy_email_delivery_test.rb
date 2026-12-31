require "test_helper"

# #1018 (ISC-856) — LE JOURNAL D'ENVOI A DEUX POPULATIONS.
#
# Un envoi AUTOMATIQUE est idempotent : le cycle de vie ne l'envoie qu'une fois,
# et la ligne du journal EST le jeton qui l'en empêche. Un envoi MANUEL se
# répète : chaque geste écrit sa ligne.
#
# Ces deux régimes vivent dans la même table, et c'est exactement là que ça peut
# casser : sans la colonne `manual`, renvoyer une confirmation à la main poserait
# une ligne `confirmation` que `record_once!` prendrait pour la sienne. Le
# dépannage d'une personne ferait taire l'email d'une autre. Ces tests tiennent
# la frontière dans les deux sens.
class AcademyEmailDeliveryTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @activity = Project.create!(hub: @hub, name: "Journal des emails", kind: "academy",
                                academy_status: "confirmed", registration_mode: "closed",
                                creator: @user, access: "all_access")
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @participant = register!("Ada", "ada.journal@example.com")
  end

  test "record_once! ne réserve qu'une fois — la seconde tentative dit non" do
    assert AcademyEmailDelivery.record_once!(participant: @participant, kind: "confirmation")
    assert_not AcademyEmailDelivery.record_once!(participant: @participant, kind: "confirmation")
    assert_equal 1, AcademyEmailDelivery.where(participant: @participant, kind: "confirmation").count
  end

  test "la réservation automatique est marquée automatique, jamais manuelle" do
    AcademyEmailDelivery.record_once!(participant: @participant, kind: "confirmation")
    row = AcademyEmailDelivery.find_by!(participant: @participant, kind: "confirmation")
    assert_not row.manual
    assert_not_nil row.sent_at
  end

  test "une ligne manuelle N'EMPÊCHE PAS l'envoi automatique du même type" do
    AcademyEmailDelivery.record_manual!(participant: @participant, kind: "confirmation")
    assert AcademyEmailDelivery.record_once!(participant: @participant, kind: "confirmation"),
      "le renvoi manuel a consommé le jeton d'idempotence de l'envoi automatique"
    assert_equal 2, AcademyEmailDelivery.where(participant: @participant, kind: "confirmation").count
  end

  test "une ligne manuelle NE DÉCLENCHE PAS non plus un second envoi automatique" do
    AcademyEmailDelivery.record_once!(participant: @participant, kind: "confirmation")
    AcademyEmailDelivery.record_manual!(participant: @participant, kind: "confirmation")
    assert_not AcademyEmailDelivery.record_once!(participant: @participant, kind: "confirmation"),
      "la ligne manuelle a rendu son jeton à l'envoi automatique"
  end

  test "un envoi manuel s'écrit AUTANT DE FOIS qu'on le fait" do
    3.times { AcademyEmailDelivery.record_manual!(participant: @participant, kind: "payment_link") }
    rows = AcademyEmailDelivery.where(participant: @participant, kind: "payment_link")
    assert_equal 3, rows.count
    assert rows.all?(&:manual)
  end

  test "l'idempotence automatique se compte PAR SÉANCE" do
    one = class_session!("Week-end 1", Time.zone.local(2026, 10, 3, 9))
    two = class_session!("Week-end 2", Time.zone.local(2026, 11, 7, 9))

    assert AcademyEmailDelivery.record_once!(participant: @participant, kind: "reminder", schedule_entry: one)
    assert_not AcademyEmailDelivery.record_once!(participant: @participant, kind: "reminder", schedule_entry: one)
    assert AcademyEmailDelivery.record_once!(participant: @participant, kind: "reminder", schedule_entry: two),
      "la seconde séance a son propre rappel"
  end

  test "`payment_link` est un type valide du journal, et `spam` ne l'est pas" do
    assert_includes AcademyEmailDelivery::KINDS, "payment_link"
    row = AcademyEmailDelivery.new(participant: @participant, kind: "spam", sent_at: Time.current)
    assert_not row.valid?
    assert_includes row.errors[:kind], I18n.t("errors.messages.inclusion")
  end

  test "le scope `automatic` ne voit que les lignes non manuelles" do
    AcademyEmailDelivery.record_once!(participant: @participant, kind: "confirmation")
    AcademyEmailDelivery.record_manual!(participant: @participant, kind: "payment_link")
    assert_equal 1, AcademyEmailDelivery.automatic.where(participant: @participant).count
    assert_equal 2, AcademyEmailDelivery.where(participant: @participant).count
  end

  # ── LA RÈGLE DES DATES VIT DANS LE JOB (#1018) ──────────────────────────────
  # La sous-page annonce ce qui va partir ; si elle recopiait la règle, un
  # changement de délai ferait mentir l'écran sans faire rougir un test.

  test "le rappel part sept jours avant la séance, la demande de retour le lendemain de sa fin" do
    entry = class_session!("Week-end 1", Time.zone.local(2026, 10, 3, 9), Time.zone.local(2026, 10, 4, 17))
    assert_equal Date.new(2026, 9, 26), AcademyLifecycleEmailsJob.reminder_date_for(entry)
    assert_equal Date.new(2026, 10, 5), AcademyLifecycleEmailsJob.feedback_date_for(entry)
  end

  test "une séance sans fin déclarée se termine quand elle commence" do
    entry = class_session!("Journée", Time.zone.local(2026, 10, 3, 9))
    assert_equal Date.new(2026, 10, 4), AcademyLifecycleEmailsJob.feedback_date_for(entry)
  end

  test "sans type d'activité, tout est activé ; un réglage à 0 éteint son email" do
    assert AcademyLifecycleEmailsJob.type_allows?(nil, "reminder")
    type = @hub.training_types.create!(name: "Cursus", email_settings: { "reminder" => "0" })
    assert_not AcademyLifecycleEmailsJob.type_allows?(type, "reminder")
    assert AcademyLifecycleEmailsJob.type_allows?(type, "feedback")
  end

  private

  def register!(first_name, email)
    contact = @hub.contacts.create!(kind: "person", first_name: first_name, last_name: "Journal", email: email)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: Participant.new(contact: contact, status: "confirmed", source: "manual"),
      title: contact.display_name).recordable
  end

  def class_session!(title, starts_at, ends_at = nil)
    Recording.compose!(bucket: @activity, creator: @user,
      recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at),
      title: title).recordable
  end
end
