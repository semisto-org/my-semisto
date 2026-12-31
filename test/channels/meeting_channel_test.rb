require "test_helper"

# v2 — le direct de la page réunion : accès rejoué sur la visibilité du
# recording, et un signal à chaque démarrage, changement de point et fin.
class MeetingChannelTest < ActionCable::Channel::TestCase
  tests MeetingChannel

  setup do
    @organizer = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @organizer, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 2.hours.from_now, meeting_mode: true),
                                    title: "Semisto Day")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
  end

  test "un lecteur du projet s'abonne au direct de la réunion" do
    stub_connection current_user: @lecteur
    subscribe recording_id: @recording.id

    assert subscription.confirmed?
    assert_has_stream @entry.meeting_live_stream
  end

  test "un recording invisible est rejeté" do
    private = Project.create!(hub: @hub, name: "Comité restreint", kind: "circle",
                            creator: @organizer, access: "invite_only")
    agenda_private = private.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    cache = Recording.compose!(bucket: private, creator: @organizer, parent: agenda_private,
                               recordable: ScheduleEntry.new(starts_at: 1.day.from_now),
                               title: "Réunion du comité")
    stub_connection current_user: @lecteur
    subscribe recording_id: cache.id

    assert subscription.rejected?
  end

  test "démarrer, passer à un point, le terminer et terminer la réunion diffusent un signal" do
    Current.user = @organizer
    first = @entry.agenda_items.create!(title: "Météo", position: 1)
    second = @entry.agenda_items.create!(title: "Budget", position: 2)
    stream = @entry.meeting_live_stream

    assert_broadcast_on(stream, type: "changed") { @entry.start_meeting!(@organizer) }
    assert_broadcast_on(stream, type: "changed") { @entry.move_to_agenda_item!(first, @organizer) }
    assert_broadcast_on(stream, type: "changed") { @entry.finish_current_agenda_item!(@organizer) }
    assert_equal second.id, @entry.reload.current_agenda_item_id
    assert_broadcast_on(stream, type: "changed") { @entry.end_meeting!(@organizer) }
  ensure
    Current.reset
  end

  test "une tâche de la réunion ajoutée, puis cochée dans son projet, diffuse un signal" do
    Current.user = @organizer
    @project.install_tool!(kind: "todoset", name: "Tâches", creator: @organizer)
    stream = @entry.meeting_live_stream

    action = nil
    assert_broadcast_on(stream, type: "changed") do
      action = @entry.meeting_actions.create!(body: "Envoyer le devis", created_by: @organizer)
    end
    todo = action.reload.todo_recording&.recordable
    assert todo, "la tâche naît avec l'action"
    assert_broadcast_on(stream, type: "changed") { todo.complete!(by: @organizer) }
  ensure
    Current.reset
  end

  # Michael, 2026-12-21 : « le direct des réunions en cours fonctionne-t-il
  # parfaitement ? » Deux trous : une proposition de point (ou son soutien) ne
  # prévenait que la page v1, et l'arrivée d'une personne non plus.
  test "une proposition de point déposée pendant la réunion diffuse un signal" do
    Current.user = @organizer
    stream = @entry.meeting_live_stream

    assert_broadcast_on(stream, type: "changed") do
      @entry.agenda_proposals.create!(title: "Le budget du printemps", author: @lecteur)
    end
  ensure
    Current.reset
  end
end
