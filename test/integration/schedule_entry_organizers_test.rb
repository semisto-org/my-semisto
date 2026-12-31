require "test_helper"

# #746 — « qui organise » un événement, de bout en bout : le formulaire, la
# désignation et ses trois effets (notification, abonnement, rappel J-5), la
# fiche, l'agenda et l'API.
#
# Parité : Basecamp n'a PAS de champ organisateur. C'est un choix Terranova —
# quand un événement du hub approche, quelqu'un doit être explicitement
# responsable de le préparer.
class ScheduleEntryOrganizersTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    Membership.find_or_create_by!(user: @other_one, hub: @hub) { |m| m.role = "member" }
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @project.project_memberships.find_or_create_by!(user: @other_one)
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
  end

  def create_event(organizer_ids: [], participant_ids: [], starts_at: 10.days.from_now, extra: {})
    post schedule_schedule_entries_path(@schedule), params: extra.merge(
      schedule_entry: { title: "Chantier participatif",
                        starts_at: starts_at.strftime("%Y-%m-%dT%H:%M"),
                        organizer_ids: organizer_ids, participant_ids: participant_ids }
    )
    Recording.where(recordable_type: "ScheduleEntry").order(:id).last
  end

  # ── Désignation et ses effets ──────────────────────────────────────────
  test "désigner à la création notifie et abonne" do
    recording = create_event(organizer_ids: [ @other_one.id ])
    assert_equal [ @other_one ], recording.recordable.organizers.to_a
    assert recording.subscribed?(@other_one), "un organisateur suit le fil de son événement"
    assert Notification.exists?(recipient: @other_one, recording: recording, kind: "assignment")
  end

  test "on ne se notifie pas soi-même en se désignant" do
    recording = create_event(organizer_ids: [ @user.id ])
    assert_equal [ @user ], recording.recordable.organizers.to_a
    assert_not Notification.exists?(recipient: @user, recording: recording, kind: "assignment")
  end

  test "sauver la fiche SANS toucher aux organisateurs ne re-notifie personne" do
    recording = create_event(organizer_ids: [ @other_one.id ])
    entry = recording.recordable
    before = Notification.where(recipient: @other_one, recording: recording, kind: "assignment").count
    assert_equal 1, before

    patch schedule_entry_path(recording), params: {
      schedule_entry: { title: "Chantier participatif (14 h)",
                        starts_at: entry.starts_at.strftime("%Y-%m-%dT%H:%M"),
                        organizer_ids: [ @other_one.id ] }
    }
    assert_equal before, Notification.where(recipient: @other_one, recording: recording, kind: "assignment").count,
      "corriger l'heure ne doit pas repartir en notification — c'est tout l'intérêt du diff"
  end

  test "retirer un organisateur ne le DÉSABONNE pas" do
    recording = create_event(organizer_ids: [ @other_one.id ])
    entry = recording.recordable
    patch schedule_entry_path(recording), params: {
      schedule_entry: { title: "Chantier participatif",
                        starts_at: entry.starts_at.strftime("%Y-%m-%dT%H:%M"),
                        organizer_ids: [] }
    }
    assert_empty recording.recordable.reload.organizers
    assert recording.subscribed?(@other_one),
      "on ne défait pas en silence un abonnement que quelqu'un peut avoir voulu garder"
  end

  # 2026-10-21 — les organisateurs oubliaient de s'ajouter comme participants :
  # un NOUVEL organisateur rejoint les participants d'office. Les listes restent
  # distinctes.
  #
  # 2026-10-28 — c'est désormais le FORMULAIRE qui l'ajoute, à l'écran, et
  # l'auteur peut l'en retirer : quand les participants sont postés, le serveur
  # les prend tels quels. Sans eux (API, import), il ajoute toujours.
  test "un organisateur retiré des participants dans le formulaire n'y est pas remis" do
    recording = create_event(organizer_ids: [ @user.id ], participant_ids: [ @other_one.id ],
                                extra: { organizers_in_participants: "1" })
    assert_equal [ @user ], recording.recordable.organizers.to_a
    assert_equal [ @other_one.id ], recording.recordable.participant_ids
  end

  test "sans le drapeau du composer (API, import), un nouvel organisateur rejoint les participants d'office" do
    recording = create_event(organizer_ids: [ @user.id ], participant_ids: [ @other_one.id ])
    assert_equal [ @other_one.id, @user.id ].sort, recording.recordable.participant_ids.sort
  end

  test "le formulaire copie l'organisateur choisi dans les participants" do
    get new_schedule_schedule_entry_path(@schedule, ancienne: 1)
    assert_select "[data-action~='people-picker:chosen->schedule-form#organizerChosen'] [data-testid=organizers-field]"
    assert_select "[data-schedule-form-target=participants] [data-testid=participants-field]"
    assert_select "input[type=hidden][name='schedule_entry[participant_ids][]'][value='']", 1
    assert_select "input[type=hidden][name=organizers_in_participants][value='1']", 1
  end

  # ── Les écrans ─────────────────────────────────────────────────────────
  test "le formulaire offre DEUX champs de personnes, distincts" do
    get new_schedule_schedule_entry_path(@schedule, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=organizers-field]"
    assert_select "[data-testid=participants-field]"
    assert_select "input[name='schedule_entry[organizer_ids][]']", false # aucun présélectionné
    assert_select "[data-testid=organizers-input]"
  end

  # ── L'API ──────────────────────────────────────────────────────────────
  test "l'API expose les organisateurs et accepte les ids en écriture" do
    recording = create_event
    # Le token en clair n'existe que sur l'instance qui vient de le créer
    # (`attr_reader :raw_token`) — c'est le sens même du stockage haché.
    token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: %w[projecto])
    headers = { "Authorization" => "Bearer #{token.raw_token}" }

    patch "/api/v1/recordings/#{recording.id}", params: { organizer_ids: [ @other_one.id ] }, headers: headers, as: :json
    assert_response :success
    assert_equal [ @other_one ], recording.recordable.reload.organizers.to_a
    assert recording.subscribed?(@other_one), "l'API abonne comme l'écran — le geste ne dépend pas de la porte"

    get "/api/v1/recordings/#{recording.id}", headers: headers
    assert_response :success
    organizers = JSON.parse(response.body).dig("recording", "event", "organizers") ||
                    JSON.parse(response.body).dig("event", "organizers")
    assert_equal [ @other_one.id ], organizers.map { |o| o["id"] }
    assert_equal [ @other_one.display_name ], organizers.map { |o| o["name"] }

    # Liste vide = on retire tout le monde (sémantique PATCH).
    patch "/api/v1/recordings/#{recording.id}", params: { organizer_ids: [] }, headers: headers, as: :json
    assert_response :success
    assert_empty recording.recordable.reload.organizers
  end
end
