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
class MeetingFinitionsWebTest < ActionDispatch::IntegrationTest
  setup do
    @orga = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga,
                               access: "all_access")
    [ @orga, @lecteur ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
  end

  def editer!(titre, debut, fin = nil, type: nil)
    recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
                                   recordable: ScheduleEntry.new(starts_at: debut, ends_at: fin, meeting_type: type),
                                   title: titre)
    entry = recording.recordable
    entry.designate_organizers!([ @orga.id ])
    entry.designate_participants!([ @orga.id, @lecteur.id ])
    entry
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  # ── La langue ───────────────────────────────────────────────────────────────

  # ISC-1053 (#1167) — LA PHRASE A CHANGÉ DE SENS, pas seulement d'accord. Elle
  # disait « Pas encore de to-dos — le tri se fait après la réunion » ; depuis
  # que chaque action crée sa tâche à la seconde où on l'écrit, cette négation
  # serait devenue un mensonge. Ce que le pied du panneau doit dire maintenant,
  # c'est OÙ la tâche atterrit — et la vérification de langue porte là-dessus.
  test "le pied du panneau dit où atterrit la tâche, et nomme la liste de la réunion" do
    # Le pied du panneau Actions ne se rend que PENDANT la réunion — c'est là
    # que la phrase se lit.
    entry = editer!("Semisto Day", 2.days.ago.change(hour: 9), 2.days.ago.change(hour: 17))
    entry.start_meeting!(@orga)
    entry.meeting_actions.create!(body: "Signer le devis", created_by: @orga)

    connecter @orga
    get schedule_entry_path(entry.recording)
    # Retouche Michael (2026-09-21) : plus de phrase de pied dans le relevé.
    assert_select "[data-testid=meeting-actions-hint]", count: 0
    assert_select "body", text: /Pas encore de to-dos/, count: 0
  end

  test "« Présent·e pendant la réunion » — dit au survol de l'avatar, sans accord à décider" do
    entry = editer!("Semisto Day", 2.days.ago.change(hour: 9), 2.days.ago.change(hour: 17))
    entry.start_meeting!(@orga)
    entry.touch_presence!(@orga)
    entry.end_meeting!(@orga)

    connecter @orga
    get schedule_entry_path(entry.recording)
    assert_select "[data-testid=meeting-participant][data-user-id='#{@orga.id}'] [data-testid=meeting-attended-mark][title=?]",
                  "Présent·e pendant la réunion"
  end

  test "« aucune faite sur 1 » plutôt que « 0 faite sur 1 »" do
    type = @hub.meeting_types.create!(name: "Semisto Day")
    juin = editer!("Semisto Day — été", 60.days.ago.change(hour: 9), nil, type: type)
    juin.meeting_actions.create!(body: "Signer le devis", created_by: @orga, owner: @orga)
    septembre = editer!("Semisto Day — automne", 3.days.from_now.change(hour: 9), nil, type: type)

    connecter @orga
    get schedule_entry_path(septembre.recording)
    assert_select "[data-testid=last-time-tally-count]", text: "aucune faite sur 1"
  end

  test "« le 1er septembre » dans l'horodatage du compte rendu de Nova" do
    entry = editer!("Semisto Day", 2.days.ago.change(hour: 9), 2.days.ago.change(hour: 17))
    entry.start_meeting!(@orga)
    entry.end_meeting!(@orga)
    travel_to Time.zone.local(2026, 9, 1, 17, 32) do
      entry.write_nova_minutes!("<h2>L'essentiel</h2><p>Trois chiffres.</p>")
    end

    connecter @orga
    get schedule_entry_path(entry.recording)
    assert_select "[data-testid=meeting-minutes-stamp]", text: /le 1er septembre/
  end

  test "les autres jours du mois restent cardinaux" do
    entry = editer!("Semisto Day", 2.days.ago.change(hour: 9), 2.days.ago.change(hour: 17))
    entry.start_meeting!(@orga)
    entry.end_meeting!(@orga)
    travel_to Time.zone.local(2026, 9, 4, 17, 32) do
      entry.write_nova_minutes!("<h2>L'essentiel</h2><p>Trois chiffres.</p>")
    end

    connecter @orga
    get schedule_entry_path(entry.recording)
    assert_select "[data-testid=meeting-minutes-stamp]", text: /le 4 septembre/
  end

  # ── Le sélecteur de type au formulaire de CRÉATION ──────────────────────────

  test "le composer du calendrier général porte le sélecteur de type de réunion" do
    @hub.meeting_types.create!(name: "Semisto Day")
    connecter @orga
    get new_calendar_event_path
    assert_response :success
    assert_select "[data-testid=meeting-type-row]", 1,
      "c'est LE formulaire par lequel on crée le plus d'événements — il l'ignorait"
    assert_select "select[data-testid=meeting-type-select] option", text: "Semisto Day"
    assert_select "input[data-testid=meeting-type-new]", count: 0
  end

  test "le composer d'un projet le porte aussi, et la création POSE le type" do
    type = @hub.meeting_types.create!(name: "Semisto Day")
    connecter @orga
    get new_schedule_schedule_entry_path(@schedule)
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
    connecter @orga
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
