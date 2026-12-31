require "test_helper"

# T10 Réunions (#997) — LES FINITIONS relevées en vérification prod le
# 2026-09-01. Petites, visibles, et chacune fausse pour une raison différente :
#   • « Pas encore DES to-dos » — négation ;
#   • « PRÉSENT·ES pendant la réunion » — un accord imposé à des gens dont on ne
#     sait rien ;
#   • « 0 faite sur 1 » — la règle de pluriel française range 0 avec 1, et le
#     compte se lit alors comme un chiffre qu'on a oublié d'écrire ;
#   • « le 1 septembre » — en français, seul le premier jour du mois est ordinal ;
#   • le sélecteur de TYPE de réunion absent du formulaire de CRÉATION — celui
#     par lequel on crée le plus d'événements.
class MeetingFinishingsWebTest < ActionDispatch::IntegrationTest
  setup do
    @organizer = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer,
                               access: "all_access")
    [ @organizer, @lecteur ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
  end

  def edit!(title, start, finish = nil, type: nil)
    recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
                                   recordable: ScheduleEntry.new(starts_at: start, ends_at: finish, meeting_type: type),
                                   title: title)
    entry = recording.recordable
    entry.designate_organizers!([ @organizer.id ])
    entry.designate_participants!([ @organizer.id, @lecteur.id ])
    entry
  end

  def sign_in(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  # ── La langue ───────────────────────────────────────────────────────────────

  # ── Le sélecteur de type au formulaire de CRÉATION ──────────────────────────

  test "le composer du calendrier général porte le sélecteur de type de réunion" do
    @hub.meeting_types.create!(name: "Semisto Day")
    sign_in @organizer
    get new_calendar_event_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=meeting-type-row]", 1,
      "c'est LE formulaire par lequel on crée le plus d'événements — il l'ignorait"
    assert_select "select[data-testid=meeting-type-select] option", text: "Semisto Day"
    assert_select "input[data-testid=meeting-type-new]", count: 0
  end

  test "le composer d'un projet le porte aussi, et la création POSE le type" do
    type = @hub.meeting_types.create!(name: "Semisto Day")
    sign_in @organizer
    get new_schedule_schedule_entry_path(@schedule, ancienne: 1)
    assert_select "[data-testid=meeting-type-row]", 1

    post schedule_schedule_entries_path(@schedule), params: {
      schedule_entry: { title: "Semisto Day — hiver", meeting_type_id: type.id,
                        starts_at_date: 30.days.from_now.to_date.iso8601, starts_at_time: "09:30" }
    }
    assert_equal type.id, ScheduleEntry.joins(:recording).order(:id).last.meeting_type_id
  end

  # 2026-11-27 (Michael) — le composer ne crée plus de type : un nom neuf
  # glissé dans la requête est ignoré, le type reste celui choisi (ou aucun).
  test "un nom de type NEUF envoyé au composer ne crée rien" do
    sign_in @organizer
    assert_no_difference -> { @hub.meeting_types.count } do
      post calendar_events_path, params: {
        target_project_id: @project.id,
        schedule_entry: { title: "Comité de gestion", new_meeting_type_name: "Comité",
                          starts_at_date: 20.days.from_now.to_date.iso8601, starts_at_time: "18:00" }
      }
    end
    assert_nil ScheduleEntry.joins(:recording).order(:id).last.meeting_type
  end
end
