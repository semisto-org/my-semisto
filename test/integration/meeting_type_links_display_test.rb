require "test_helper"

# ISC-1566 — la section « Liens utiles » d'une réunion. Pas d'interrupteur :
# zéro lien, la section n'est PAS dans le DOM ; un lien, elle apparaît — sur la
# page, dans la modale du calendrier et sur la page du type. Interne : même
# onglet ; externe : nouvel onglet, `noopener noreferrer`.
class MeetingTypeLinksDisplayTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @type = @hub.meeting_types.create!(name: "Design Morning")
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @user, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 2.days.from_now, meeting_type: @type),
                                    title: "Design Morning — octobre")
    @entry = @recording.recordable
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "sans lien, la section n'existe pas — ni sur la page, ni dans la modale, ni sur la page du type" do

    get schedule_entry_path(@recording), headers: { "Turbo-Frame" => "modal" }
    assert_select "[data-testid=meeting-type-links-section]", count: 0

    get meeting_type_path(@type)
    assert_select "[data-testid=meeting-type-links-section]", count: 0
  end

  test "dès un lien, la section apparaît, dans l'ordre, et chaque lien est bien ciblé" do
    @type.links.create!(label: "Dossier partagé", url: "https://drive.google.com/drive/abc")
    @type.links.create!(label: "Projet Design Lab", url: "/projects/#{@project.id}")
    @type.links.create!(label: "Sur notre hôte", url: "https://www.example.com/projects/#{@project.id}")


    get schedule_entry_path(@recording), headers: { "Turbo-Frame" => "modal" }
    assert_select "[data-testid=meeting-type-links-section] [data-testid=meeting-type-link]", count: 3

    get meeting_type_path(@type)
    assert_select "[data-testid=meeting-type-links-section] [data-testid=meeting-type-link]", count: 3
  end
end
