require "test_helper"

# Michael, 2026-12-16 (Weekly Academy) — un point non traité part à la
# prochaine réunion du même type, comme PROPOSITION : l'ordre du jour de la
# prochaine reste aux mains de ses organisateurs. Le point reste ici, non
# traité, et se lit « Reporté au … ». Rejouer le geste ne double rien.
class ApiAgendaItemPostponeTest < ActionDispatch::IntegrationTest
  setup do
    @organizer = users(:one)
    @participant = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @participant ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @type = @hub.meeting_types.create!(name: "Weekly Academy")
    @entry = reunion!("Weekly Academy — 16 déc.", 2.hours.ago)
    @recording = @entry.recording
    @entry.designate_organizers!([ @organizer.id ])
    @entry.designate_participants!([ @participant.id ])
    Current.user = @organizer
    @point = @entry.agenda_items.create!(kind: "point", title: "Étalement des paiements", description: "<ul><li>6 mois max</li></ul>")
    @pause = @entry.agenda_items.create!(kind: "pause", duration_minutes: 10)
    Current.user = nil
    @auth_organizer = jeton(@organizer)
    @auth_participant = jeton(@participant)
  end

  def jeton(u) = { "Authorization" => "Bearer #{ApiToken.create!(user: u, hub: @hub, name: "cli-#{u.id}").raw_token}" }
  def json = JSON.parse(response.body)
  def url(item) = "/api/v1/recordings/#{@recording.id}/agenda_items/#{item.id}/postpone"

  def reunion!(title, at_time)
    Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: at_time, ends_at: at_time + 1.hour, meeting_type: @type, meeting_mode: true),
      title: title).recordable
  end

  test "sans prochaine réunion du type, le refus est nommé et porte son message" do
    post url(@point), headers: @auth_organizer
    assert_response :unprocessable_content
    assert_equal "no_next_meeting", json.dig("error", "code")
  end

  test "l'organisateur reporte : une proposition naît dans la prochaine, une seule, le point reste ici" do
    following = reunion!("Weekly Academy — 23 déc.", 7.days.from_now)

    assert_difference -> { following.agenda_proposals.count }, 1 do
      post url(@point), headers: @auth_organizer
      assert_response :success
    end
    assert_equal following.recording.id, json.dig("postponed_to", "recording_id")
    proposal = following.agenda_proposals.last
    assert_equal "Étalement des paiements", proposal.title
    assert_equal @entry, proposal.postponed_from
    assert_equal @organizer, proposal.author
    assert_includes proposal.description, "6 mois max"
    assert AgendaItem.exists?(@point.id)

    assert_no_difference -> { AgendaProposal.count } do
      post url(@point), headers: @auth_organizer
      assert_response :success
    end
    assert_equal proposal, @point.reload.postponed_proposal
  end

  test "un participant qui n'organise pas ne reporte pas ; une pause ne se reporte pas" do
    reunion!("Weekly Academy — 23 déc.", 7.days.from_now)
    post url(@point), headers: @auth_participant
    assert_response :forbidden
    assert_equal "organizers_only", json.dig("error", "code")

    post url(@pause), headers: @auth_organizer
    assert_response :unprocessable_content
    assert_equal "pause_not_postponable", json.dig("error", "code")
  end
end
