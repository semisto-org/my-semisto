require "test_helper"

# #1030 — « Toute l'activité », relu. Neuf retours d'usage de Michael sur un
# écran qui fonctionnait mais se lisait mal : filtres en `<select>` nus, date en
# texte, lignes sans icône, et rien qui distingue un projet qui compte d'un
# autre.
#
# Ce banc prouve ce qui se lit dans le HTML : les deux sélecteurs partagés et
# leur repli sans JavaScript, la pastille de date et son infobulle, les visages
# derrière le compte de personnes actives, l'icône de chaque type, et le fait que
# les filtres portent toujours sur TOUT le fil — pas sur les cent dernières
# lignes. La géométrie (deux colonnes en large, empilées en étroit) est mesurée
# au navigateur par `activity_design_test`.
class ActivityScreenTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @hub.ensure_default_poles!
    sign_in_as @user
    post switch_hub_path(@hub)

    @academy = @hub.poles.find_by(canonical_key: "academy")
    @cursus = projet("Cursus 2026-2027", pole: @academy)
    @sans_pole = projet("Ateliers du samedi")
  end

  # ── ISC-869 — LE SÉLECTEUR DE PROJET, PARTOUT LE MÊME ──────────────────────

  test "le filtre par projet est le sélecteur partagé, groupé par pôle et coloré" do
    evenement(@cursus, "Inscriptions ouvertes")

    get activity_feed_path
    assert_response :success

    assert_select "[data-testid=activity-project-field]", 1
    # Les options sont GROUPÉES par pôle côté serveur : le groupement vaut donc
    # aussi sans JavaScript, et la recherche construite par-dessus lit ce
    # groupement au lieu d'en inventer un second.
    assert_select "[data-testid=activity-project-select] optgroup[label=?]", @academy.label do
      assert_select "option[value=?]", @cursus.id.to_s, 1
    end
    assert_select "[data-testid=activity-project-select] optgroup[label=?]", I18n.t("ui.pf_no_pole") do
      assert_select "option[value=?]", @sans_pole.id.to_s, 1
    end
    # La couleur du pôle voyage sur l'option : c'est elle qui devient la pastille
    # ronde devant le nom, dans la liste comme sur le bouton.
    assert_select "option[value=?][data-color=?]", @cursus.id.to_s, DashboardHelper::POLE_HEX["academy"], 1
    # Et la recherche : un champ, une liste, un message de liste vide.
    assert_select "[data-testid=activity-project-search]", 1
    assert_select "[data-testid=activity-project-list]", 1
  end

  # Le repli sans JavaScript n'est pas une option : c'est la règle du dépôt pour
  # ce genre de champ (`_people_field`, `contact-picker`, `select-search`). Ce que
  # le formulaire soumet reste un `<select>` — et, comme le filtre du fil compte
  # sur `onchange` pour partir, un bouton de secours l'accompagne.
  test "le sélecteur de projet fonctionne sans JavaScript" do
    evenement(@cursus, "Inscriptions ouvertes")
    evenement(@sans_pole, "Programme d'automne")

    get activity_feed_path
    assert_select "select[name=project_id][data-testid=activity-project-select]", 1
    assert_select "[data-testid=activity-project-submit]", 1,
      "sans JS, `onchange` ne soumet rien — il faut un bouton"

    # La soumission NATIVE du <select> filtre vraiment.
    get activity_feed_path(project_id: @cursus.id)
    assert_match "Inscriptions ouvertes", response.body
    assert_no_match(/Programme d'automne/, response.body)
    assert_select "[data-testid=activity-project-select] option[selected][value=?]", @cursus.id.to_s, 1
  end

  # La règle de visibilité ne bouge pas : proposer un projet dont on ne verrait
  # aucun événement serait un filtre qui ment.
  test "le sélecteur ne propose pas un projet dont on ne verrait rien" do
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")
    secret = Project.create!(hub: @hub, name: "Projet confidentiel", kind: "circle",
                             creator: @autre, access: "invite_only")

    get activity_feed_path
    assert_select "[data-testid=activity-project-select] option[value=?]", secret.id.to_s, 0
  end

  # Le MÊME partial sur les deux autres écrans de filtre recensés.
  test "les deux autres écrans de filtre rendent le même sélecteur" do
    get timesheets_report_path
    assert_response :success
    assert_select "[data-testid=project-field]", 1
    assert_select "select[name=project_id][data-testid=project-select]", 1

    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    get hub_settings_new_reassignment_path
    assert_response :success
    assert_select "[data-testid=reassign-project-field]", 1
    assert_select "select[name=project_id][data-testid=reassign-project-select]", 1
  end

  # ── ISC-870 — LE FILTRE PAR PERSONNE MONTRE LES VISAGES ────────────────────

  test "le filtre par personne est le sélecteur de personnes, en sélection unique" do
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }

    get activity_feed_path
    assert_select "[data-testid=activity-person-field]", 1
    # SÉLECTION UNIQUE : le secours est un `<select>` simple avec son option
    # vide, pas un `<select multiple>` d'où l'on ne pourrait choisir qu'un nom.
    assert_select "select[name=person_id][data-testid=activity-person-fallback]" do
      assert_select "[multiple]", 0
      assert_select "option[value='']", 1
    end
    # Le catalogue porte la personne ENTIÈRE — nom, e-mail, couleur de pastille —
    # puisque c'est ce que le composant affiche.
    assert_select "[data-testid=activity-person-field] template [data-email=?]", @autre.email_address, 1

    get activity_feed_path(person_id: @autre.id)
    assert_select "[data-testid=activity-person-token]", 1,
      "la personne choisie est rendue en jeton PAR LE SERVEUR — sinon l'écran s'ouvrirait sans dire sur qui il filtre"
  end

  # ── ISC-872 — LE FILTRE TEXTE DIT CE QU'IL FAIT ────────────────────────────

  test "le champ texte annonce qu'il réduit l'affichage, pas qu'il cherche" do
    get activity_feed_path
    assert_select "[data-testid=activity-text-filter][placeholder=?]", I18n.t("ui.activity_filter_ph"), 1
    assert_select "[data-testid=activity-text-filter][title=?]", I18n.t("ui.activity_filter_hint"), 1
  end

  # Le filtrage reste appliqué en SQL AVANT la limite. Filtré après coup, le
  # champ n'aurait cherché que dans les 100 dernières lignes et se serait tu sur
  # tout le reste — et la première page aurait eu l'air juste.
  test "les filtres portent sur TOUT le fil, pas sur les cent dernières lignes" do
    ancien = evenement(@cursus, "Aiguille dans la botte", quand: 3.days.ago)
    board = @sans_pole.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    Event.insert_all(
      Array.new(ActivityController::PAGE_LIMIT + 20) do |i|
        moment = Time.current - i.minutes
        { action: "created", actor_id: @user.id, bucket_id: @sans_pole.id,
          target_type: "Recording", target_id: board.id, details: {},
          created_at: moment, updated_at: moment }
      end
    )

    # Sans filtre, l'événement ancien est hors de la première tranche.
    get activity_feed_path
    assert_no_match(/Aiguille dans la botte/, response.body)

    # Filtré par projet : on le trouve.
    get activity_feed_path(project_id: @cursus.id)
    assert_match "Aiguille dans la botte", response.body

    # Filtré par texte : idem.
    get activity_feed_path(q: "Aiguille")
    assert_match "Aiguille dans la botte", response.body
    assert_equal ancien.bucket_id, @cursus.id
  end

  # ── ISC-873 — LA DATE PREND LA FORME D'UNE DATE D'ÉVÉNEMENT ────────────────

  test "chaque journée porte la pastille de date, et son infobulle dit la date entière" do
    evenement(@cursus, "Inscriptions ouvertes")

    get activity_feed_path
    assert_select "[data-testid=activity-day] [data-testid=date-chip]", 1
    assert_select "[data-testid=date-chip][title=?]",
      I18n.l(Date.current, format: :long_with_weekday), 1,
      "la pastille abrège (« SEP / 2 ») — l'infobulle rend l'année et le jour de la semaine"
  end

  # La pastille est la MÊME que celle de la fiche d'événement : un seul partial,
  # deux appelants. Deux dessins auraient divergé au premier ajustement.
  test "la fiche d'événement rend la même pastille" do
    schedule = @cursus.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    recording = Recording.compose!(bucket: @cursus, creator: @user, parent: schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.from_now.change(hour: 10),
                                    ends_at: 2.days.from_now.change(hour: 12)),
      title: "Visite de terrain")

    get schedule_entry_path(recording)
    assert_response :success
    assert_select "[data-testid=date-chip]", minimum: 1
  end

  # ── ISC-874 — « N PERSONNES ACTIVES » MONTRE LES PERSONNES ─────────────────

  test "le compte de personnes actives est suivi de leurs visages" do
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
    @cursus.project_memberships.find_or_create_by!(user: @autre)
    evenement(@cursus, "Par moi")
    evenement(@cursus, "Par elle", acteur: @autre)

    get activity_feed_path
    assert_select "[data-testid=activity-actors]", text: I18n.t("ui.activity_actors", count: 2)
    assert_select "[data-testid=activity-actor-avatars]", 1 do
      # Un visage par personne, pas un par événement.
      assert_select "span[title]", 2
    end
  end

  # ── ISC-875 — CHAQUE LIGNE PORTE L'ICÔNE DE SON TYPE ───────────────────────

  test "chaque ligne du résumé porte l'icône de son type" do
    evenement(@cursus, "Inscriptions ouvertes")
    evenement(@cursus, "Guide de plantation", recordable: Document.new)

    get activity_feed_path
    assert_select "[data-testid=wrapup-item]", 2
    assert_select "[data-testid=wrapup-item-icon] svg", 2, "aucune ligne sans glyphe"
  end

  # ── LE RÉSUMÉ NE SE TAIT PAS SUR CE QUI N'EST PAS UN OBJET ────────────────
  # Trouvé en retirant la frise : un renommage de projet, un réglage, une
  # ouverture de portail visent le projet lui-même ou un objet hors spine. Le
  # résumé liste des OBJETS TOUCHÉS — il les laissait donc de côté, et la frise
  # était le seul endroit où ils se lisaient. Elle partie, le fil se serait tu
  # sur eux sans que rien ne le dise : exactement le défaut que les marqueurs de
  # silence servent à éviter.
  test "un geste sans objet — un renommage — se lit quand même dans le résumé" do
    patch project_path(@cursus), params: { project: { name: "Cursus 2027-2028" } }

    get activity_feed_path
    assert_response :success
    assert_select "[data-testid=wrapup-deed]", 1
    assert_match "a renommé le projet", response.body
    assert_match "Cursus 2027-2028", response.body
  end

  # ── ISC-940/941 — LE REPLI PAR OBJET GOUVERNANT, À L'ÉCRAN ────────────────
  # Le moteur est prouvé nu par `activity_days_folding_test` ; ici on prouve que
  # l'écran le REND : une ligne, ses acteurs, et le lien vers l'objet.

  test "quinze objets posés sur un plan font UNE ligne, qui mène au plan" do
    design = Project.create!(hub: @hub, name: "Jardin-forêt de Maëlle", kind: "design", creator: @user)
    design.project_memberships.find_or_create_by!(user: @user)
    plan = Recording.compose!(bucket: design, creator: @user, recordable: Concept.new, title: "Plan")
    15.times do |i|
      marqueur = Recording.compose!(bucket: design, creator: @user, parent: plan,
                                    recordable: PlantMarker.new(x: 0.3, y: 0.4, number: i + 1), title: nil)
      marqueur.record_event!(actor: @user, action: "created")
    end

    get activity_feed_path
    assert_response :success

    assert_select "[data-testid=wrapup-fold][data-fold=plan]", 1, "quinze marqueurs, une ligne"
    assert_select "[data-testid=wrapup-fold][data-fold=plan][href=?]", concept_path(plan)
    assert_match "Le plan a été mis à jour", response.body
    assert_select "[data-testid=wrapup-fold-actors]", text: @user.display_name
    assert_select "[data-testid=wrapup-item]", 0, "aucun marqueur ne garde une ligne à lui"
  end

  test "trois actualisations du hill chart font UNE ligne, nommée" do
    todoset = @cursus.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    3.times do
      instantane = Recording.compose!(bucket: @cursus, creator: @user, parent: todoset,
                                      recordable: HillChartSnapshot.new(positions: {}), title: nil)
      instantane.record_event!(actor: @user, action: "hill_charted")
    end

    get activity_feed_path
    assert_response :success

    assert_select "[data-testid=wrapup-fold][data-fold=hill_chart]", 1
    assert_select "[data-testid=wrapup-fold][data-fold=hill_chart][href=?]", todoset_path(todoset)
    assert_match "Hill Chart mis à jour", response.body
    assert_no_match(/actualisé l'avancement/, response.body)
  end

  private

  def projet(nom, pole: nil)
    p = Project.create!(hub: @hub, name: nom, kind: "circle", creator: @user, pole: pole)
    p.project_memberships.find_or_create_by!(user: @user)
    p
  end

  def evenement(projet, titre, acteur: @user, quand: nil, recordable: nil)
    board = (@boards ||= {})[projet.id] ||=
      projet.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    recording = Recording.compose!(bucket: projet, creator: acteur, parent: board,
                                   recordable: recordable || Message.new, title: titre)
    evenement = recording.record_event!(actor: acteur, action: "created")
    Event.where(id: evenement.id).update_all(created_at: quand) if quand
    evenement.reload
  end
end
