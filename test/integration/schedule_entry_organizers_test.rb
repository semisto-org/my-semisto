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
    @autre = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @project.project_memberships.find_or_create_by!(user: @autre)
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
  end

  def creer_evenement(organizer_ids: [], participant_ids: [], starts_at: 10.days.from_now, extra: {})
    post schedule_schedule_entries_path(@schedule), params: extra.merge(
      schedule_entry: { title: "Chantier participatif",
                        starts_at: starts_at.strftime("%Y-%m-%dT%H:%M"),
                        organizer_ids: organizer_ids, participant_ids: participant_ids }
    )
    Recording.where(recordable_type: "ScheduleEntry").order(:id).last
  end

  # ── Désignation et ses effets ──────────────────────────────────────────
  test "désigner à la création notifie et abonne" do
    recording = creer_evenement(organizer_ids: [ @autre.id ])
    assert_equal [ @autre ], recording.recordable.organizers.to_a
    assert recording.subscribed?(@autre), "un organisateur suit le fil de son événement"
    assert Notification.exists?(recipient: @autre, recording: recording, kind: "assignment")
  end

  test "on ne se notifie pas soi-même en se désignant" do
    recording = creer_evenement(organizer_ids: [ @user.id ])
    assert_equal [ @user ], recording.recordable.organizers.to_a
    assert_not Notification.exists?(recipient: @user, recording: recording, kind: "assignment")
  end

  test "sauver la fiche SANS toucher aux organisateurs ne re-notifie personne" do
    recording = creer_evenement(organizer_ids: [ @autre.id ])
    entry = recording.recordable
    avant = Notification.where(recipient: @autre, recording: recording, kind: "assignment").count
    assert_equal 1, avant

    patch schedule_entry_path(recording), params: {
      schedule_entry: { title: "Chantier participatif (14 h)",
                        starts_at: entry.starts_at.strftime("%Y-%m-%dT%H:%M"),
                        organizer_ids: [ @autre.id ] }
    }
    assert_equal avant, Notification.where(recipient: @autre, recording: recording, kind: "assignment").count,
      "corriger l'heure ne doit pas repartir en notification — c'est tout l'intérêt du diff"
  end

  test "retirer un organisateur ne le DÉSABONNE pas" do
    recording = creer_evenement(organizer_ids: [ @autre.id ])
    entry = recording.recordable
    patch schedule_entry_path(recording), params: {
      schedule_entry: { title: "Chantier participatif",
                        starts_at: entry.starts_at.strftime("%Y-%m-%dT%H:%M"),
                        organizer_ids: [] }
    }
    assert_empty recording.recordable.reload.organizers
    assert recording.subscribed?(@autre),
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
    recording = creer_evenement(organizer_ids: [ @user.id ], participant_ids: [ @autre.id ],
                                extra: { organizers_in_participants: "1" })
    assert_equal [ @user ], recording.recordable.organizers.to_a
    assert_equal [ @autre.id ], recording.recordable.participant_ids
  end

  test "sans le drapeau du composer (API, import), un nouvel organisateur rejoint les participants d'office" do
    recording = creer_evenement(organizer_ids: [ @user.id ], participant_ids: [ @autre.id ])
    assert_equal [ @autre.id, @user.id ].sort, recording.recordable.participant_ids.sort
  end

  test "le formulaire copie l'organisateur choisi dans les participants" do
    get new_schedule_schedule_entry_path(@schedule)
    assert_select "[data-action~='people-picker:chosen->schedule-form#organizerChosen'] [data-testid=organizers-field]"
    assert_select "[data-schedule-form-target=participants] [data-testid=participants-field]"
    assert_select "input[type=hidden][name='schedule_entry[participant_ids][]'][value='']", 1
    assert_select "input[type=hidden][name=organizers_in_participants][value='1']", 1
  end

  # ── Les écrans ─────────────────────────────────────────────────────────
  test "le formulaire offre DEUX champs de personnes, distincts" do
    get new_schedule_schedule_entry_path(@schedule)
    assert_response :success
    assert_select "[data-testid=organizers-field]"
    assert_select "[data-testid=participants-field]"
    assert_select "input[name='schedule_entry[organizer_ids][]']", false # aucun présélectionné
    assert_select "[data-testid=organizers-input]"
  end

  test "la fiche dit « Organisé par … », et se tait quand personne n'organise" do
    recording = creer_evenement(organizer_ids: [ @autre.id ])
    get schedule_entry_path(recording)
    assert_response :success
    assert_select "[data-testid=event-organizers]"
    assert_match I18n.t("ui.cal_organized_by"), response.body
    assert_match @autre.display_name, response.body

    sans = creer_evenement
    get schedule_entry_path(sans)
    assert_select "[data-testid=event-organizers]", 0
  end

  # ── L'API ──────────────────────────────────────────────────────────────
  test "l'API expose les organisateurs et accepte les ids en écriture" do
    recording = creer_evenement
    # Le token en clair n'existe que sur l'instance qui vient de le créer
    # (`attr_reader :raw_token`) — c'est le sens même du stockage haché.
    token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: %w[projecto])
    entetes = { "Authorization" => "Bearer #{token.raw_token}" }

    patch "/api/v1/recordings/#{recording.id}", params: { organizer_ids: [ @autre.id ] }, headers: entetes, as: :json
    assert_response :success
    assert_equal [ @autre ], recording.recordable.reload.organizers.to_a
    assert recording.subscribed?(@autre), "l'API abonne comme l'écran — le geste ne dépend pas de la porte"

    get "/api/v1/recordings/#{recording.id}", headers: entetes
    assert_response :success
    organisateurs = JSON.parse(response.body).dig("recording", "event", "organizers") ||
                    JSON.parse(response.body).dig("event", "organizers")
    assert_equal [ @autre.id ], organisateurs.map { |o| o["id"] }
    assert_equal [ @autre.display_name ], organisateurs.map { |o| o["name"] }

    # Liste vide = on retire tout le monde (sémantique PATCH).
    patch "/api/v1/recordings/#{recording.id}", params: { organizer_ids: [] }, headers: entetes, as: :json
    assert_response :success
    assert_empty recording.recordable.reload.organizers
  end
end
