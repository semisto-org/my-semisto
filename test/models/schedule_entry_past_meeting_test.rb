require "test_helper"

# T10 Réunions (#997, retour de vérification prod 2026-09-01) — « CETTE RÉUNION
# A EU LIEU », au modèle.
#
# Le défaut qu'il ferme, mesuré en prod sur le CA du 17/08/2026 : la réunion
# s'est tenue — participants, compte rendu, pièces jointes — mais personne n'a
# cliqué « Démarrer » (la fonction n'existait pas). `end_meeting!` exige un
# démarrage ; l'événement ne pouvait donc PLUS JAMAIS atteindre « terminée », et
# tout l'après lui était fermé pour toujours.
#
# Ce que ce banc prouve : le geste n'est offert et n'aboutit QUE sur un
# événement passé, jamais démarré, et par un organisateur ; il pose les DEUX
# horodatages d'un coup ; il refuse les heures qui ne tiennent pas debout ; et
# il n'invente aucun présent réel.
class ScheduleEntryPastMeetingTest < ActiveSupport::TestCase
  setup do
    @organizer = users(:one)
    @simple = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    @project.project_memberships.find_or_create_by!(user: @simple)
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
  end

  def evenement(starts_at:, ends_at: nil, titre: "CA du 17 août")
    recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
                                   recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at),
                                   title: titre)
    entry = recording.recordable
    entry.designate_organizers!([ @organizer.id ])
    entry
  end

  def past = @past ||= evenement(starts_at: 15.days.ago.change(hour: 18), ends_at: 15.days.ago.change(hour: 20))

  # ── Le geste, et ce qu'il ouvre ─────────────────────────────────────────────

  test "une réunion passée jamais démarrée peut être enregistrée comme tenue, aux horaires prévus" do
    entry = past
    assert entry.can_record_past_meeting?
    assert entry.meeting_upcoming?, "avant le geste, elle est encore « à venir » — c'est le défaut"

    entry.record_past_meeting!(@organizer)

    assert entry.meeting_ended?, "l'après s'ouvre enfin : compte rendu, tri des actions, dernière fois"
    assert_equal 15.days.ago.change(hour: 18).to_i, entry.meeting_started_at.to_i
    assert_equal 15.days.ago.change(hour: 20).to_i, entry.meeting_ended_at.to_i
    assert_not entry.can_record_past_meeting?, "le geste ne se propose plus une fois posé"
  end

  test "les horaires proposés priment sur les horaires prévus" do
    entry = past
    start = 15.days.ago.change(hour: 19, min: 15)
    finish = 15.days.ago.change(hour: 21, min: 40)

    entry.record_past_meeting!(@organizer, started_at: start, ended_at: finish)

    assert_equal start.to_i, entry.meeting_started_at.to_i
    assert_equal finish.to_i, entry.meeting_ended_at.to_i
  end

  test "sans heure de fin prévue, la fin plausible est une heure après le début — jamais « maintenant »" do
    entry = evenement(starts_at: 30.days.ago.change(hour: 9), ends_at: nil)
    entry.record_past_meeting!(@organizer)

    assert_equal 30.days.ago.change(hour: 10).to_i, entry.meeting_ended_at.to_i,
      "une réunion d'il y a un mois ne s'est pas terminée aujourd'hui"
  end

  test "aucun présent réel n'est inventé" do
    entry = past
    entry.designate_participants!([ @organizer.id, @simple.id ])
    entry.record_past_meeting!(@organizer)

    assert_empty entry.attended_users.to_a,
      "personne n'était sur la page : prétendre le contraire écrirait un fait faux dans le compte rendu"
  end

  # ── Les refus ───────────────────────────────────────────────────────────────

  test "un non-organisateur ne rattrape rien" do
    entry = past
    assert_raises(ScheduleEntry::NotOrganizerError) { entry.record_past_meeting!(@simple) }
    assert entry.reload.meeting_upcoming?
  end

  test "une réunion À VENIR n'a pas eu lieu" do
    entry = evenement(starts_at: 3.days.from_now.change(hour: 9), ends_at: 3.days.from_now.change(hour: 12))

    assert_not entry.can_record_past_meeting?
    error = assert_raises(ScheduleEntry::MeetingStateError) { entry.record_past_meeting!(@organizer) }
    assert_match(/pas passée/, error.message)
  end

  test "une réunion DÉJÀ démarrée ne se rattrape pas — elle se termine" do
    entry = past
    entry.start_meeting!(@organizer)

    assert_not entry.can_record_past_meeting?
    assert_raises(ScheduleEntry::MeetingStateError) { entry.record_past_meeting!(@organizer) }
  end

  test "une fin qui précède le début, ou qui tombe dans le futur, est refusée" do
    entry = past

    assert_raises(ScheduleEntry::MeetingStateError) do
      entry.record_past_meeting!(@organizer, started_at: 15.days.ago.change(hour: 20), ended_at: 15.days.ago.change(hour: 18))
    end
    assert_raises(ScheduleEntry::MeetingStateError) do
      entry.record_past_meeting!(@organizer, ended_at: 2.days.from_now)
    end
    assert entry.reload.meeting_upcoming?, "aucun refus ne laisse la moitié du geste posée"
  end

  test "un événement sans date ne peut rien rattraper" do
    recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
                                   recordable: ScheduleEntry.new(starts_at: nil), title: "Sans date")
    entry = recording.recordable
    entry.designate_organizers!([ @organizer.id ])

    assert_not entry.can_record_past_meeting?
    assert_raises(ScheduleEntry::MeetingStateError) { entry.record_past_meeting!(@organizer) }
  end
end
