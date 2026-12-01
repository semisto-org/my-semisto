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
    get schedule_entry_path(@recording)
    assert_response :success
    assert_select("[data-testid=event-meeting-type]", { count: 1 },
                  "le type est bien affiché : c'est l'absence de liens qui retire la section")
    assert_select "[data-testid=meeting-type-links-section]", count: 0
    assert_not_includes response.body, "Liens utiles"

    get schedule_entry_path(@recording), headers: { "Turbo-Frame" => "modal" }
    assert_select "[data-testid=meeting-type-links-section]", count: 0

    get meeting_type_path(@type)
    assert_select "[data-testid=meeting-type-links-section]", count: 0
  end

  test "dès un lien, la section apparaît, dans l'ordre, et chaque lien est bien ciblé" do
    @type.links.create!(label: "Dossier partagé", url: "https://drive.google.com/drive/abc")
    @type.links.create!(label: "Projet Design Lab", url: "/projects/#{@project.id}")
    @type.links.create!(label: "Sur notre hôte", url: "https://www.example.com/projects/#{@project.id}")

    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-type-links-section]", count: 1 do
      assert_select "h2", text: "Liens utiles"
      liens = css_select("[data-testid=meeting-type-link]")
      assert_equal [ "Dossier partagé", "Projet Design Lab", "Sur notre hôte" ], liens.map { |n| n.text.squish.sub(/ \(s'ouvre.*\)\z/, "") }

      externe, interne, meme_hote = liens
      assert_equal "_blank", externe["target"]
      assert_equal "noopener noreferrer", externe["rel"]
      assert_equal "external", externe["data-link-kind"]
      assert_select externe, "svg", 1, "la petite flèche « externe »"

      assert_nil interne["target"], "un chemin interne s'ouvre dans le même onglet"
      assert_equal "internal", interne["data-link-kind"]
      assert_equal "_top", interne["data-turbo-frame"], "on sort de la modale du calendrier"

      assert_nil meme_hote["target"], "une adresse complète sur notre hôte est interne"
    end

    get schedule_entry_path(@recording), headers: { "Turbo-Frame" => "modal" }
    assert_select "[data-testid=meeting-type-links-section] [data-testid=meeting-type-link]", count: 3

    get meeting_type_path(@type)
    assert_select "[data-testid=meeting-type-links-section] [data-testid=meeting-type-link]", count: 3
  end

  test "hors mode réunion, le type n'est pas lu : pas de section (ISC-1257)" do
    @type.links.create!(label: "Dossier", url: "/x")
    @entry.update!(meeting_mode: false)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-type-links-section]", count: 0
  end

  test "un événement sans type n'a pas de section" do
    @type.links.create!(label: "Dossier", url: "/x")
    @entry.update!(meeting_type: nil)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-type-links-section]", count: 0
  end

  test "le libellé est échappé" do
    @type.links.create!(label: "<script>alert(1)</script>", url: "/x")
    get schedule_entry_path(@recording)
    assert_not_includes response.body, "<script>alert(1)</script>"
    assert_select "[data-testid=meeting-type-link]", text: "<script>alert(1)</script>"
  end
end
