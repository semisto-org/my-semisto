require "test_helper"

# T10 Réunions (#997) — LA BOUCLE, par l'ÉCRAN.
#
# Ce qui fait qu'une réunion en appelle une autre : le rappel J-5 enrichi
# (ISC-826), l'appel à sujets J-7 (ISC-827), le mode projection (ISC-830),
# « Planifier la prochaine » sans date (ISC-833), la page du type et son
# registre des décisions (ISC-834) — et le rattrapage d'une réunion tenue sans
# qu'on ait cliqué « Démarrer » (retour de vérification prod).
class MeetingLoopWebTest < ActionDispatch::IntegrationTest
  setup do
    @orga = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @type = @hub.meeting_types.create!(name: "Semisto Day", description: "un par trimestre")
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga,
                               access: "all_access")
    [ @orga, @lecteur ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    @juin = editer!("Semisto Day — été", 90.days.ago.change(hour: 9), 90.days.ago.change(hour: 17))
    @recording = @juin.recording
  end

  def editer!(titre, debut, fin = nil, type: @type)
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

  def terminer!(entry)
    entry.start_meeting!(@orga)
    entry.end_meeting!(@orga)
    entry
  end

  # ── ISC-834 — la page du type ───────────────────────────────────────────────

  test "la ligne Type mène à la page du type (« voir les précédents »)" do
    connecter @orga
    get schedule_entry_path(@recording)
    assert_select "[data-testid=event-meeting-type-link]", text: "voir les précédents" do |lien|
      assert_equal meeting_type_path(@type), lien.first["href"]
    end
  end

  test "la page du type liste ses éditions avec leur taux d'actions, et agrège les décisions" do
    @juin.meeting_actions.create!(body: "Recompter la caisse", created_by: @orga).settle!
    @juin.meeting_actions.create!(body: "Signer le devis", created_by: @orga)
    @juin.update!(minutes: "<h2>Décisions</h2><ul><li>Un second devis avant signature.</li></ul>")
    editer!("Semisto Day — automne", 10.days.ago.change(hour: 9))

    connecter @orga
    get meeting_type_path(@type)
    assert_response :success
    assert_select "[data-testid=meeting-type-title]", text: "Semisto Day"
    assert_select "[data-testid=meeting-type-edition]", 2
    assert_select "[data-testid=meeting-type-edition-tally]", text: /1 faite sur 2/
    assert_select "[data-testid=meeting-type-decision]", text: "Un second devis avant signature."
  end

  test "une édition d'un projet fermé n'apparaît pas sur la page du type" do
    ferme = Project.create!(hub: @hub, name: "Bureau", kind: "circle", creator: @orga, access: "invite_only")
    calendrier = ferme.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    Recording.compose!(bucket: ferme, creator: @orga, parent: calendrier,
                       recordable: ScheduleEntry.new(starts_at: 5.days.ago, meeting_type: @type),
                       title: "Semisto Day — fermé")

    connecter @lecteur
    get meeting_type_path(@type)
    assert_response :success
    assert_select "[data-testid=meeting-type-edition]", 1
    assert_select "body", text: /Semisto Day — fermé/, count: 0
  end

  test "un type d'un autre hub est introuvable depuis ce hub" do
    autre = Hub.create!(name: "Bruxelles", slug: "bxl-loop").meeting_types.create!(name: "Comité")
    connecter @orga
    get meeting_type_path(autre)
    assert_response :not_found
  end

  # ── ISC-833 — planifier la prochaine ────────────────────────────────────────

  test "le geste n'apparaît qu'une fois la réunion terminée, et seulement si elle est typée" do
    connecter @orga
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-next-edition]", count: 0

    terminer!(@juin)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-next-edition-link]", text: "Planifier la prochaine"

    sans_type = terminer!(editer!("Chantier", 20.days.ago.change(hour: 9), nil, type: nil))
    get schedule_entry_path(sans_type.recording)
    assert_select "[data-testid=meeting-next-edition]", count: 0
  end

  test "ISC-1450 — quand la prochaine édition existe déjà, le callout la nomme et ne propose plus de planifier" do
    terminer!(@juin)
    connecter @orga

    # Aucune suivante : le callout propose de planifier.
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-next-edition][data-state=open]"
    assert_select "[data-testid=meeting-next-edition-link]", text: "Planifier la prochaine"
    assert_select "[data-testid=meeting-next-edition-known]", count: 0

    # Une suivante du même type, après celle-ci : le callout la nomme, avec son
    # lien, et le bouton disparaît — c'est l'incohérence vécue au premier CA,
    # la prochaine en lien en haut et « Planifier la prochaine » en bas.
    octobre = editer!("Semisto Day — automne", 30.days.from_now.change(hour: 9), 30.days.from_now.change(hour: 17))
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-next]", 1, "l'en-tête la lie déjà"
    assert_select "[data-testid=meeting-next-edition][data-state=planned]"
    assert_select "[data-testid=meeting-next-edition-link]", count: 0
    assert_select "[data-testid=meeting-next-edition-known]", text: /Prochaine édition :/
    assert_select "[data-testid=meeting-next-edition-existing]",
                  text: I18n.l(octobre.starts_at.to_date, format: :long_with_weekday) do |lien|
      assert_equal schedule_entry_path(octobre.recording), lien.first["href"]
    end

    # Une édition ANTÉRIEURE ne compte pas comme « prochaine ».
    octobre.recording.trash!
    editer!("Semisto Day — printemps", 180.days.ago.change(hour: 9), 180.days.ago.change(hour: 17))
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-next-edition][data-state=open]"
    assert_select "[data-testid=meeting-next-edition-link]", text: "Planifier la prochaine"
  end

  test "le composer de la prochaine édition s'ouvre SANS date, mais avec le type et les personnes" do
    terminer!(@juin)
    connecter @orga
    get new_schedule_entry_next_edition_path(@recording)
    assert_response :success

    # LA décision de Michael : la date est vide à l'initialisation.
    assert_select "input#schedule_entry_starts_at_date" do |champs|
      assert_nil champs.first["value"].presence, "la date reste VIDE — on ne choisit pas le jour à sa place"
      assert_equal "required", champs.first["required"],
        "vide ET obligatoire : sinon la composition retomberait en silence sur « dans une heure »"
    end
    # Le type repart, prêt : c'est lui qui tient la lignée et « La dernière fois ».
    assert_select "select[name='schedule_entry[meeting_type_id]'] option[selected][value=?]", @type.id.to_s
    # Le titre par défaut est le NOM DU TYPE, jamais « Semisto Day — été » recopié.
    assert_select "input[name='schedule_entry[title]'][value=?]", "Semisto Day"
    # Les personnes repartent avec.
    assert_select "input[name='schedule_entry[organizer_ids][]'][value=?]", @orga.id.to_s
    assert_select "input[name='schedule_entry[participant_ids][]'][value=?]", @lecteur.id.to_s
  end

  test "planifier la prochaine sur une réunion non terminée est refusé" do
    connecter @orga
    get new_schedule_entry_next_edition_path(@recording)
    assert_redirected_to schedule_entry_path(@recording)
    assert_match(/typée et terminée/, flash[:alert])
  end

  test "la prochaine édition créée retrouve la précédente — la boucle est bouclée" do
    terminer!(@juin)
    connecter @orga
    post schedule_schedule_entries_path(@schedule), params: {
      schedule_entry: { title: "Semisto Day — automne", meeting_type_id: @type.id,
                        starts_at_date: 30.days.from_now.to_date.iso8601, starts_at_time: "09:30" }
    }
    suivante = ScheduleEntry.joins(:recording).order(:id).last
    assert_equal @type.id, suivante.meeting_type_id
    assert_equal @juin.id, suivante.previous_meeting(@orga).id
  end

  # ── ISC-830 — le mode projection ────────────────────────────────────────────

  test "le mur montre le point courant en grand, et s'abonne à son propre flux" do
    @juin.start_meeting!(@orga)
    point = @juin.agenda_items.create!(kind: "point", title: "Parcelle sud", position: 1, duration_minutes: 30)
    @juin.agenda_items.create!(kind: "point", title: "Le bar en self-service", position: 2)
    @juin.move_to_agenda_item!(point, @orga)

    connecter @orga
    get schedule_entry_projection_path(@recording)
    assert_response :success
    assert_select "[data-testid=meeting-projection]"
    assert_select "[data-testid=projection-current-title]", text: /Parcelle sud/
    assert_select "[data-testid=projection-position]", text: "Point 1 sur 2"
    assert_select "[data-testid=projection-agenda-item]", text: /Le bar en self-service/
    assert_select "turbo-cable-stream-source", 1, "le mur suit l'avancement sans qu'on touche l'écran"
    # Pas de chrome d'app : un écran projeté qui porte des affordances est un
    # écran que personne ne peut cliquer.
    assert_select "[data-testid=perma-toolbar]", count: 0
    assert_select "form", count: 0
  end

  test "le mur montre le DESCRIPTIF du point courant, et rien quand il n'y en a pas (#1254)" do
    @juin.start_meeting!(@orga)
    decrit = @juin.agenda_items.create!(kind: "point", title: "Parcelle sud", position: 1,
                                        description: "<p>On tranche l'irrigation avant l'hiver.</p>")
    nu = @juin.agenda_items.create!(kind: "point", title: "Le bar en self-service", position: 2)
    @juin.move_to_agenda_item!(decrit, @orga)

    connecter @orga
    get schedule_entry_projection_path(@recording)
    assert_response :success
    assert_select "[data-testid=projection-current-description]", text: /irrigation/
    # Sous le grand titre, et AVANT l'extrait de note : le contexte d'abord.
    assert_operator response.body.index("projection-current-title"), :<,
                    response.body.index("projection-current-description")

    @juin.move_to_agenda_item!(nu, @orga)
    get schedule_entry_projection_path(@recording)
    assert_select "[data-testid=projection-current-description]", count: 0
  end

  test "le mur dit l'état quand rien n'est en cours" do
    connecter @orga
    get schedule_entry_projection_path(@recording)
    assert_select "[data-testid=projection-upcoming]"

    terminer!(@juin)
    get schedule_entry_projection_path(@recording)
    assert_select "[data-testid=projection-no-current]", text: /Réunion terminée/
  end

  test "le lien du mur n'est offert que pendant la réunion" do
    connecter @orga
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-projection-link]", count: 0

    @juin.start_meeting!(@orga)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-projection-link]", text: "Mode projection"
  end

  # ── #1170 — CE TEST A CHANGÉ DE VERDICT, ET C'EST LE RENVERSEMENT ──────────
  #
  # Il disait 404 : un projet `invite_only` était invisible. Depuis la décision de
  # Michael du 2026-09-09 (« il n'y aurait pas de projet secret dans Terranova »),
  # `invite_only` ne gouverne plus que l'ÉCRITURE : le mur d'un projet du hub se
  # LIT par tout membre du hub. Ce qui reste fermé — et ce que ce test garde
  # désormais — c'est d'y ÉCRIRE : aucune affordance rendue, et le modèle refuse.
  test "le mur d'un projet fermé se LIT, mais ne s'écrit pas (#1170)" do
    ferme = Project.create!(hub: @hub, name: "Bureau", kind: "circle", creator: @orga, access: "invite_only")
    calendrier = ferme.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    cachee = Recording.compose!(bucket: ferme, creator: @orga, parent: calendrier,
                                recordable: ScheduleEntry.new(starts_at: 1.hour.ago), title: "Bureau")

    connecter @lecteur
    get schedule_entry_projection_path(cachee)
    assert_response :success

    # La frontière, elle, est au modèle (ISC-1072).
    assert_not ferme.writable_by?(@lecteur)
  end

  # ── ISC-826 — le rappel J-5 enrichi ─────────────────────────────────────────

  test "la ligne du rappel porte les deux comptes et le lien vers l'ordre du jour" do
    septembre = editer!("Semisto Day — automne", 5.days.from_now.change(hour: 9))
    septembre.agenda_items.create!(kind: "point", title: "Météo", position: 1)
    @juin.meeting_actions.create!(body: "Signer le devis", created_by: @orga)
    @juin.meeting_actions.create!(body: "Écrire le protocole", created_by: @orga)
    Notification.create!(recipient: @orga, actor: @orga, recording: septembre.recording, kind: "reminder")

    connecter @orga
    get panneau_notifications_path
    assert_select "[data-testid=notif-meeting-brief]", text: /2 tâches encore ouvertes de la dernière fois/
    assert_select "[data-testid=notif-meeting-brief]", text: /1 point à l'ordre du jour/
    assert_select "[data-testid=notif-meeting-agenda]" do |lien|
      assert_equal "#{schedule_entry_path(septembre.recording)}#ordre-du-jour", lien.first["href"]
    end
  end

  test "un rappel d'événement ordinaire reste nu — rien à préparer" do
    ordinaire = editer!("Chantier participatif", 5.days.from_now.change(hour: 9), nil, type: nil)
    Notification.create!(recipient: @orga, actor: @orga, recording: ordinaire.recording, kind: "reminder")

    connecter @orga
    get panneau_notifications_path
    assert_select "[data-testid=notif-meeting-brief]", count: 0
  end

  # ── ISC-827 — l'appel à sujets ──────────────────────────────────────────────

  test "la ligne de l'appel à sujets dit ce qu'on attend" do
    Notification.create!(recipient: @lecteur, actor: @orga, recording: @recording, kind: "meeting_topics")

    connecter @lecteur
    get panneau_notifications_path
    assert_select "[data-testid=notif-topics-invite]", text: /Propose tes points sur la fiche de la réunion/
  end

  # ── « Cette réunion a eu lieu » (retour de vérification prod) ────────────────

  test "le rattrapage n'est offert qu'aux organisateurs, sur un événement passé jamais démarré" do
    connecter @orga
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-held-open]", text: "Cette réunion a eu lieu"

    connecter @lecteur
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-held]", count: 0

    connecter @orga
    futur = editer!("Semisto Day — hiver", 30.days.from_now.change(hour: 9))
    get schedule_entry_path(futur.recording)
    assert_select "[data-testid=meeting-held]", count: 0
  end

  test "le rattrapage ouvre l'après : la réunion devient terminée, sans présents inventés" do
    connecter @orga
    post meeting_held_schedule_entry_path(@recording), params: {
      schedule_entry: { meeting_started_at_date: 90.days.ago.to_date.iso8601, meeting_started_at_time: "09:00",
                        meeting_ended_at_date: 90.days.ago.to_date.iso8601, meeting_ended_at_time: "17:00" }
    }
    assert_redirected_to schedule_entry_path(@recording)
    @juin.reload
    assert @juin.meeting_ended?
    assert_empty @juin.attended_users.to_a

    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-minutes-section]", 1, "le compte rendu s'ouvre enfin"
    assert_select "[data-testid=meeting-held]", count: 0
  end

  test "un POST forgé par un non-organisateur est refusé" do
    connecter @lecteur
    post meeting_held_schedule_entry_path(@recording)
    assert_redirected_to schedule_entry_path(@recording)
    assert_match(/organisateur/, flash[:alert])
    assert @juin.reload.meeting_upcoming?
  end
end
