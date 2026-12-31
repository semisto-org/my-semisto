require "test_helper"

# Phase 12 T3 — le MODE RÉUNION par l'écran : avancement manuel du point
# courant (ISC-828 — 204 + diffusion, 403 forgé, 409 hors réunion), deux
# colonnes + bandeau + Participants pendant (ISC-819/823), Participants sous
# l'en-tête + présents réels après (ISC-820/D12), et séparateurs du fil
# dérivés des horodatages (ISC-829/D15). La preuve du live est comptée par
# `assert_broadcasts` : un abonnement Turbo vaut pour le document entier.
class MeetingModeWebTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  setup do
    @organizer = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 7.days.from_now.change(hour: 9, min: 30),
                                    ends_at: 7.days.from_now.change(hour: 16, min: 30)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
    @entry.designate_participants!([ @organizer.id, @lecteur.id ])
    Current.user = @organizer
    @weather = @entry.agenda_items.create!(kind: "point", title: "Météo et tour d'ouverture", duration_minutes: 15, position: 0)
    @summary = @entry.agenda_items.create!(kind: "point", title: "Bilan du cursus", duration_minutes: 30, position: 1)
    Current.user = nil
  end

  def agenda_stream = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :agenda ])
  def meeting_stream = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :meeting ])

  # ── L'avancement manuel (ISC-828) ───────────────────────────────────────────

  test "l'organisateur passe au point puis le termine — 204, diffusion section + bandeau" do
    @entry.start_meeting!(@organizer)
    sign_in_as @organizer
    post switch_hub_path(@hub)

    assert_broadcasts agenda_stream, 1 do
      assert_broadcasts meeting_stream, 1 do
        patch schedule_entry_current_agenda_item_path(@recording), params: { agenda_item_id: @weather.id }, as: :json
      end
    end
    assert_response :no_content
    assert_equal @weather, @entry.reload.current_agenda_item
    assert_not_nil @entry.current_agenda_item_since

    post finish_schedule_entry_current_agenda_item_path(@recording)
    assert_response :no_content
    assert_equal @summary, @entry.reload.current_agenda_item, "« Terminer ce point » avance au suivant"
  end

  test "un POST forgé par un non-organisateur est un 403, rien ne bouge" do
    @entry.start_meeting!(@organizer)
    sign_in_as @lecteur
    post switch_hub_path(@hub)

    patch schedule_entry_current_agenda_item_path(@recording), params: { agenda_item_id: @weather.id }, as: :json
    assert_response :forbidden
    assert_nil @entry.reload.current_agenda_item_id

    post finish_schedule_entry_current_agenda_item_path(@recording)
    assert_response :forbidden
  end

  test "hors réunion, l'avancement est un 409 — l'état n'existe que pendant" do
    sign_in_as @organizer
    post switch_hub_path(@hub)

    patch schedule_entry_current_agenda_item_path(@recording), params: { agenda_item_id: @weather.id }, as: :json
    assert_response :conflict
    assert_nil @entry.reload.current_agenda_item_id
  end

  # ── La page pendant (ISC-819/823/828) ───────────────────────────────────────

  # ── La page après (ISC-820/829, D12/D15) ────────────────────────────────────

  private

  def comment(text, at:)
    Recording.compose!(bucket: @project, creator: @lecteur, parent: @recording,
                       recordable: Comment.new(body: text), title: nil)
             .tap { |r| r.update_columns(created_at: at) }
  end
end
