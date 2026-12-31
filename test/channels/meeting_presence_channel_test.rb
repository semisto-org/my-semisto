require "test_helper"

# Phase 12 T3 (ISC-819) — le canal de présence : accès rejoué sur la visibilité
# du recording, battement qui enregistre (et marque « présent réel » pendant la
# réunion), rediffusion de la section Participants SEULEMENT quand l'affichage
# change, et délai de grâce au départ (un job soldera, jamais d'extinction
# immédiate).
class MeetingPresenceChannelTest < ActionCable::Channel::TestCase
  tests MeetingPresenceChannel
  include ActiveJob::TestHelper

  setup do
    @organizer = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @organizer, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 2.hours.from_now),
                                    title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
  end

  def meeting_stream = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :meeting ])

  test "s'abonner enregistre la présence et rediffuse la section Participants" do
    stub_connection current_user: @lecteur

    assert_broadcasts(meeting_stream, 1) do
      subscribe recording_id: @recording.id
    end
    assert subscription.confirmed?
    assert_equal [ @lecteur.id ], @entry.present_user_ids
  end

  test "le battement de croisière ne rediffuse pas ; pendant la réunion il allume le présent réel" do
    stub_connection current_user: @lecteur
    subscribe recording_id: @recording.id

    # Croisière : rien ne change à l'écran, on ne broadcast pas la page en boucle.
    assert_broadcasts(meeting_stream, 0) { perform :beat }
    assert_equal [], @entry.attended_users.pluck(:id), "avant la réunion, pas de présent réel"

    # La réunion démarre alors qu'elle est en croisière depuis plus que la
    # grâce : le battement suivant allume « présent réel » → rediffusion.
    travel(ScheduleEntry::PRESENCE_GRACE + 5.seconds) do
      @entry.start_meeting!(@organizer)
      assert_broadcasts(meeting_stream, 1) { perform :beat }
    end
    assert_equal [ @lecteur.id ], @entry.attended_users.pluck(:id)
  end

  test "démarrer la réunion allume aussitôt ceux dont la page est ouverte" do
    @entry.update!(meeting_mode: true)
    stub_connection current_user: @lecteur
    subscribe recording_id: @recording.id
    assert_equal [], @entry.attended_users.pluck(:id)

    @entry.start_meeting!(@organizer)
    assert_equal [ @lecteur.id ], @entry.attended_users.pluck(:id), "sans attendre le battement suivant"
  end

  test "v2 : l'arrivée pendant la réunion relit la page React chez tous, la croisière non" do
    @entry.update!(meeting_mode: true)
    @entry.start_meeting!(@organizer)
    stub_connection current_user: @lecteur

    assert_broadcasts(@entry.meeting_live_stream, 1) { subscribe recording_id: @recording.id }
    assert_equal [ @lecteur.id ], @entry.attended_users.pluck(:id)
    assert_broadcasts(@entry.meeting_live_stream, 0) { perform :beat }
  end

  test "un recording invisible (projet fermé) est rejeté — et n'apprend rien" do
    private = Project.create!(hub: @hub, name: "Comité restreint", kind: "circle",
                            creator: @organizer, access: "invite_only")
    agenda_private = private.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    cache = Recording.compose!(bucket: private, creator: @organizer, parent: agenda_private,
                               recordable: ScheduleEntry.new(starts_at: 1.day.from_now),
                               title: "Réunion du comité")

    # users(:two) n'est ni admin ni membre du projet fermé : reject, zéro trace.
    stub_connection current_user: @lecteur
    subscribe recording_id: cache.id
    assert subscription.rejected?
    assert_equal 0, cache.recordable.meeting_presences.count
  end

  test "un recording qui n'est pas un événement est rejeté" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @organizer).root_recording
    stub_connection current_user: @lecteur

    subscribe recording_id: board.id
    assert subscription.rejected?
  end

  test "le départ n'éteint rien tout de suite : il programme le job de grâce" do
    stub_connection current_user: @lecteur
    subscribe recording_id: @recording.id

    assert_enqueued_with(job: MeetingPresenceSweepJob) { unsubscribe }
    # Le battement reste frais : le job, en rejouant la section, montrera encore
    # le rond vert si la personne est revenue entre-temps.
    assert_equal [ @lecteur.id ], @entry.present_user_ids
  end
end
