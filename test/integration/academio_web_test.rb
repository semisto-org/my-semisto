require "test_helper"

# Phase 6b.1 (ISC-242) — Academio est une LENTILLE sur les projets `kind: academy` :
# elle liste les activités de formation du hub + leur planning (ScheduleEntry), sans
# aucun nouveau modèle. Grant-gated (`academio`), isolée par hub. Ce test couvre la
# garde de grant, la liste, la fiche et le planning côté serveur (rapide, fiable) ;
# le rendu visuel + screenshots vivent dans le system test.
class AcademioWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    @activity = Project.create!(hub: @hub, name: "Formation taille douce", kind: "academy", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.participant_list_root(creator: @user) # l'outil « Formation »
    schedule = @activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    @session = Recording.compose!(bucket: @activity, creator: @user, parent: schedule,
                                  recordable: ScheduleEntry.new(starts_at: 3.days.from_now.change(hour: 10),
                                                                ends_at: 3.days.from_now.change(hour: 12),
                                                                location: "Serre"),
                                  title: "Session — Taille des fruitiers")

    # Un projet non-academy dans le même hub : ne doit JAMAIS apparaître dans la lentille.
    @other = Project.create!(hub: @hub, name: "Jardin des Sources", kind: "design", creator: @user)
  end

  test "the Academio activities list (no coming-soon skeleton)" do
    get academio_activities_path
    assert_response :success
    # Retour terrain du 2026-10-05 : le h1 reste « Academy » sur toutes les
    # sections — on ne « quitte » pas la page en changeant d'onglet. Depuis le
    # 2026-10-28, plus de titre de section ni de phrase d'intro : l'onglet dit tout.
    assert_select "h1", text: I18n.t("academio.title")
    assert_select "[data-testid=academio-section-heading]", 0
    assert_select "[data-testid=academio-tab-activities][aria-current=page]"
    assert_match "Formation taille douce", response.body
    # Isolation par kind — mesurée sur le CONTENU de la lentille (`main`), pas sur
    # la page entière : depuis le 2026-08-17 le menu de saut de l'en-tête liste
    # les projets du hub partout, comme leur menu logo — c'est de la navigation,
    # pas une fuite de la lentille.
    assert_not_includes css_select("main").map(&:text).join, "Jardin des Sources"
    assert_no_match I18n.t("interface.coming_soon"), response.body
  end

  test "the frise lists academy sessions across the hub" do
    get academio_activities_path
    assert_response :success
    assert_select "[data-testid=saison-frise-row]", text: /Formation taille douce/
    assert_select "[data-testid=saison-frise-block] .sr-only", text: "Session — Taille des fruitiers"
  end

  # ISC-840 — la fiche d'une SESSION a quitté la lentille : sa carte mène à la
  # page de son outil « Formation », dans le projet. Depuis l'étape 6 de la
  # refonte, `academio/activities/:id` est la page d'une ACTIVITÉ du catalogue
  # (un TrainingType) — un id de projet n'y ouvre rien.
  test "the activity card links to the Formation tool page inside the project" do
    get academio_activities_path
    assert_response :success
    assert_select "[data-testid=academio-sessions] a[href=?]", "/app/academy/sessions/#{@list.id}/apercu"

    get academio_activity_path(@activity)
    assert_response :not_found
  end

  # Repli : une activité sans son outil ne peut pas mener à une page qui n'existe
  # pas — la carte retombe sur le projet, d'où l'outil est visible.
  test "an activity without its Formation tool falls back to the project page" do
    orpheline = Project.create!(hub: @hub, name: "Atelier sans outil", kind: "academy", creator: @user)
    orpheline.project_memberships.create!(user: @user)

    get academio_activities_path
    assert_response :success
    assert_select "a[href=?]", project_path(orpheline)
  end

  test "a user without the academio grant is refused" do
    sign_in_as users(:two) # pas de grant academio
    get academio_activities_path
    assert_redirected_to root_path
    assert_equal I18n.t("flash.tenancy.interface_denied"), flash[:alert]
  end

  # ── #995 — une activité annulée n'a plus de séances à l'écran ───────────────
  #
  # Chaque test mesure LES DEUX faits : la séance de l'activité vivante est là,
  # celle de l'annulée n'y est pas. Une sonde qui n'assure que l'absence passerait
  # aussi sur une page vide.
  # Les deux sessions sont rangées sous la même activité du catalogue : c'est sa
  # page qui porte le widget « Prochaines sessions » depuis l'étape 6.
  def taille
    @taille ||= @hub.training_types.create!(name: "Taille", color: TrainingType::COLORS.first).tap do |type|
      @activity.update!(training_type: type)
    end
  end

  def cancelled_activity_with_session
    activity = Project.create!(hub: @hub, name: "Cursus annulé", kind: "academy",
                              academy_status: "cancelled", creator: @user, training_type: taille)
    activity.project_memberships.create!(user: @user)
    schedule = activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    Recording.compose!(bucket: activity, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: 4.days.from_now.change(hour: 9),
                                                     ends_at: 4.days.from_now.change(hour: 17)),
                       title: "Séance annulée")
    activity
  end

  test "le widget « Prochaines sessions » ignore les séances d'une activité annulée" do
    cancelled_activity_with_session

    get academio_activity_path(taille)
    assert_response :success
    assert_match "Session — Taille des fruitiers", response.body, "la séance de l'activité vivante reste affichée"
    assert_no_match(/Séance annulée/, response.body)
  end

  # ISC-1038 (#1161) — une SÉANCE annulée (l'événement lui-même, pas l'activité)
  # sort de la frise : elle ne doit pas annoncer une journée qui n'aura pas lieu.
  test "la frise ignore une SÉANCE annulée, et la reprend au rétablissement" do
    @session.recordable.cancel!(@user)
    get academio_activities_path
    assert_response :success
    assert_select "[data-testid=saison-frise-block]", 0

    @session.recordable.reinstate!(@user)
    get academio_activities_path
    assert_select "[data-testid=saison-frise-block]", 1
  end

  test "la frise ignore les séances d'une activité annulée" do
    cancelled_activity_with_session

    get academio_activities_path
    assert_response :success
    assert_select "[data-testid=saison-frise-block] .sr-only", text: "Session — Taille des fruitiers"
    assert_select "[data-testid=saison-frise-block] .sr-only", text: "Séance annulée", count: 0
  end

  # 2026-10-28 — les sessions passées (faites ou annulées) se retrouvent repliées
  # sous les sessions à venir, sur la page Activités.
  test "les sessions passées sont repliées sous celles à venir" do
    passee = Project.create!(hub: @hub, name: "Formation greffe", kind: "academy", creator: @user, academy_status: "done")
    passee.project_memberships.create!(user: @user)

    get academio_activities_path
    assert_select "[data-testid=past-activities]", text: /Formation greffe/
    assert_select "[data-testid=past-activities]", text: /Formation taille douce/, count: 0
  end

  test "lever l'annulation fait réapparaître les séances, sans purge ni intervention" do
    activity = cancelled_activity_with_session

    get academio_activity_path(taille)
    assert_no_match(/Séance annulée/, response.body)

    activity.update!(academy_status: "confirmed")

    get academio_activity_path(taille)
    assert_response :success
    assert_match "Séance annulée", response.body, "on filtre, on ne supprime pas"
  end

  test "hub isolation: an academy activity from another hub is not listed" do
    other_hub = hubs(:catalunya)
    Project.create!(hub: other_hub, name: "Formation Catalane", kind: "academy", creator: @user)

    get academio_activities_path
    assert_response :success
    assert_no_match "Formation Catalane", response.body
  end

  # Retour terrain du 2026-10-05 : la coordination ne trouvait aucun geste pour
  # créer une session. Elle se crée depuis la lentille (« Organiser une session »,
  # sur la page de son activité), et la session créée ramène dans sa fiche
  # « Formation » — pas dans la page Projecto.
  test "une session se crée DEPUIS Academy et y revient" do
    # Depuis Academy, c'est toujours une formation : le type ne se choisit pas
    # (Michael, 2026-10-05), il voyage en champ caché.
    get new_project_path(kind: "academy", return_to: "academio")
    assert_select "select[name='project[kind]']", 0
    assert_select "input[type=hidden][name='project[kind]'][value=academy]"

    # Hors lentille, « Formation » n'est plus proposé (Michael, 2026-10-28) :
    # le type demandé retombe sur le défaut.
    get new_project_path(kind: "academy")
    assert_select "select[name='project[kind]'] option[value=academy]", 0
    assert_select "select[name='project[kind]'] option[selected][value=circle]"

    # Et un POST forgé hors d'Academy ne fait pas naître de formation.
    post projects_path, params: { project: { name: "Formation pirate", kind: "academy" } }
    assert_equal "circle", Project.find_by(name: "Formation pirate").kind

    post projects_path(return_to: "academio"),
         params: { project: { name: "Greffe de printemps", kind: "academy" } }
    cree = Project.order(:id).last
    # Refonte, étape 6 — une session s'ouvre sur son Aperçu.
    assert_redirected_to "/app/academy/sessions/#{cree.training_root.id}/apercu"

    # La provenance ne détourne QUE ce qui la concerne.
    post projects_path(return_to: "academio"),
         params: { project: { name: "Cercle des mardis", kind: "circle" } }
    assert_redirected_to Project.order(:id).last
  end

  # ── Refonte, étape 6 — le CATALOGUE d'Activités ────────────────────────────

  # 2026-10-28 (Michael) — la page Activités montre les SESSIONS directement,
  # rangées ou non sous un type ; les deux gestes d'ajout sont en tête.
  test "Activités montre les sessions et offre les deux ajouts" do
    @activity.update!(training_type: taille, starts_on: 3.days.from_now.to_date)

    get academio_activities_path
    assert_response :success
    assert_select "[data-testid=academio-sessions] [data-testid=activity-row]", text: /Formation taille douce/
    assert_select "[data-testid=new-activity][href=?]", new_academio_activity_path,
                  text: "Ajouter une activité"
    assert_select "[data-testid=new-activity-type][href=?]", new_academio_type_path, text: "Ajouter un type d'activité"
    # Le Carnet a son onglet, « Idées ».
    assert_select "[data-testid=catalogue-carnet]", 0
    assert_select "[data-testid=academio-tab-ideas][href=?]", academio_ideas_path, text: /Idées/
  end

  test "« Ajouter un type d'activité » ouvre le formulaire complet et mène à sa page" do
    get new_academio_type_path
    assert_response :success
    assert_select "h1", text: "Ajouter un type d'activité"
    assert_select "[data-testid=training-type-form][action=?]", academio_types_path do
      assert_select "input[name='training_type[color]']"
      assert_select "[data-testid=type-website-url]"
      assert_select "[data-testid=tt-categories]"
    end

    post academio_types_path, params: { training_type: { name: "Vannerie", color: TrainingType::COLORS.third,
                                                         website_url: "https://www.semisto.org/vannerie" } }
    vannerie = @hub.training_types.find_by!(name: "Vannerie")
    assert_redirected_to academio_activity_path(vannerie)
    assert_equal TrainingType::COLORS.third, vannerie.color

    post academio_types_path, params: { training_type: { name: "" } }
    assert_response :unprocessable_entity
    assert_select "[data-testid=training-type-form]"
  end

  test "une idée notée reste dans les Idées" do
    post academio_ideas_path, params: { idea_note: { title: "Atelier semences" } }
    assert_redirected_to academio_ideas_path
    assert @hub.idea_notes.exists?(title: "Atelier semences")
  end

  test "la page d'une activité liste ses sessions et organise la suivante" do
    @activity.update!(training_type: taille)
    formatrice = taille.hub.contacts.create!(kind: "person", first_name: "Iris", last_name: "Formatrice")
    taille.update!(trainer_ids: [ formatrice.id ])

    get academio_activity_path(taille)
    assert_response :success
    assert_select "[data-testid=academio-section-heading] h2", text: "Taille"
    assert_select "[data-testid=academio-subtab-types][aria-current=page]"
    assert_select "[data-testid=activity-row][href=?]", "/app/academy/sessions/#{@list.id}/apercu"
    # 2026-10-28 — « Organiser une session » ouvre le formulaire d'activité, type choisi.
    assert_select "[data-testid=organize-session][href=?]", new_academio_activity_path(training_type_id: taille.id)
    assert_select "[data-testid=edit-activity][href=?]", edit_academio_type_path(taille, retour: "activite")

    # Le formulaire de projet (porte de l'API et des anciens liens) porte toujours
    # l'activité ; la session naît rattachée, gabarit appliqué.
    get new_project_path(kind: "academy", return_to: "academio", training_type_id: taille.id)
    assert_select "input[type=hidden][name='project[training_type_id]'][value=?]", taille.id.to_s
    post projects_path(return_to: "academio"),
         params: { project: { name: "Taille d'hiver", kind: "academy", training_type_id: taille.id } }
    session = Project.order(:id).last
    assert_equal taille, session.training_type
    assert_equal [ formatrice.id ], session.facilitator_ids
  end

  test "la fiche ouverte depuis la page de l'activité y ramène" do
    patch academio_type_path(taille, retour: "activite"), params: { training_type: { description: "Fruitiers" } }
    assert_redirected_to academio_activity_path(taille)
  end

  test "isolation : une activité d'un autre hub ne s'ouvre pas et ne s'attache pas" do
    ailleurs = hubs(:catalunya).training_types.create!(name: "Poda", color: TrainingType::COLORS.first)
    get academio_activity_path(ailleurs)
    assert_response :not_found

    get new_project_path(kind: "academy", return_to: "academio", training_type_id: ailleurs.id)
    assert_select "input[name='project[training_type_id]']", 0
    post projects_path(return_to: "academio"),
         params: { project: { name: "Poda", kind: "academy", training_type_id: ailleurs.id } }
    assert_nil Project.order(:id).last.training_type
  end
end
