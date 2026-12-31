require "test_helper"

# 2026-11-27 — Michael : « Compte-rendu d'un événement : est-il possible de
# passer facilement le compte-rendu à une personne extérieure ? » Le lien public
# de la spine s'ouvre aux événements, et ne publie QUE leur compte rendu.
class PublicMinutesTest < ActionDispatch::IntegrationTest
  setup do
    @organizer = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @other_one ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 11),
                                    location: "Les 4 Sources, Yvoir"),
      title: "Comité de pilotage")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
    @entry.designate_participants!([ @organizer.id, @other_one.id ])
    @entry.update!(notes: "<p>Note interne sur le budget</p>")
    @entry.start_meeting!(@organizer)
    @entry.end_meeting!(@organizer)
    sign_in_as @organizer
    post switch_hub_path(@hub)
  end

  def ecrire!(html = "<h2>Décisions</h2><p>On plante la haie en mars.</p>")
    patch schedule_entry_minutes_path(@recording), params: { schedule_entry: { minutes: html } }
    @entry.reload
  end

  test "la personne extérieure lit le compte rendu, et rien d'autre de la réunion" do
    ecrire!
    @recording.comment!(creator: @organizer, body: "<p>Commentaire interne</p>")
    post public_links_path, params: { recording_id: @recording.id, include_comments: "1" }
    link = @recording.reload.public_link
    assert_not link.include_comments, "les commentaires d'une réunion ne se publient jamais"

    sign_out
    get public_recording_path(link.token)
    assert_response :success
    assert_select "[data-testid='public-minutes-title']", text: /Comité de pilotage/
    assert_select "[data-testid='public-minutes-body']", text: /On plante la haie en mars/
    assert_select "[data-testid='public-minutes-facts']", text: /Les 4 Sources, Yvoir/
    assert_select "[data-testid='public-minutes-people']", text: /#{Regexp.escape(@other_one.display_name)}/
    assert_select "[data-testid='public-minutes-print']", 1
    assert_no_match(/Note interne sur le budget/, response.body)
    assert_select "[data-testid='public-comments']", 0
    assert_no_match(/Commentaire interne/, response.body)
  end

  test "un compte rendu vidé ferme le lien, avec la page de refus" do
    ecrire!
    post public_links_path, params: { recording_id: @recording.id }
    token = @recording.reload.public_link.token
    @entry.update!(minutes: "")

    sign_out
    get public_recording_path(token)
    assert_response :not_found
    assert_select "[data-testid='public-unavailable']", 1
  end

  test "un lien désactivé ne s'ouvre plus" do
    ecrire!
    post public_links_path, params: { recording_id: @recording.id }
    link = @recording.reload.public_link
    patch public_link_path(link), params: { active: "0" }

    sign_out
    get public_recording_path(link.token)
    assert_response :not_found
  end
end
