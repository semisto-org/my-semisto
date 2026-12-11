require "test_helper"

# #1171 (ISC-1077→1081) — LE CALENDRIER DU HUB MONTRE LE HUB.
#
# Michael, 2026-09-09, après la réunion Academy : « sur Notion, tout le monde
# voyait tous les événements de tout ce qui se passait chez Semisto […] un
# stagiaire ne va voir que les événements du projet sur lequel il est en stage,
# et donc il n'y a quasi rien dans son calendrier ».
#
# Le lecteur de ce banc est donc @stagiaire : membre du hub, membre d'UN SEUL
# projet, admin de rien. C'est lui qui ne voyait rien, et c'est sur lui que se
# mesure l'ouverture — comme la fermeture, qui compte tout autant : ce qui ne
# s'ouvre PAS (corbeille, gabarits, archives, calendrier éteint, autre hub) et
# ce qui ne s'élargit PAS (les tâches, le flux iCal, l'écriture).
class CalendarHubScopeTest < ActionDispatch::IntegrationTest
  setup do
    @hub       = hubs(:wallonie)
    @stagiaire = users(:two) # membre du hub, PAS admin (fixture two_wallonie)
    @patron    = users(:one) # admin du hub

    @sien     = projet_avec_agenda("Stage maraichage", access: "invite_only")
    en_tant_que_patron { @sien.project_memberships.create!(user: @stagiaire) }
    # Le projet du collectif dont le stagiaire n'est PAS membre, et qui ne
    # s'ouvrait pas à lui : c'est LE cas de l'issue.
    @collectif = projet_avec_agenda("Cursus 2026-2027", access: "invite_only")

    sign_in_as @stagiaire
    post switch_hub_path(@hub)
  end

  # ── Fabriques ───────────────────────────────────────────────────────────────

  # Le décor est posé PAR @patron, pas par le lecteur : depuis #1170 la garde
  # d'écriture (`ProjectWriteGuarded`) refuse toute écriture dans un projet dont
  # `Current.user` n'est pas membre — et c'est exactement ce que ce banc vérifie
  # par ailleurs. Monter le décor sous l'identité du stagiaire échouerait donc
  # pour la BONNE raison, et pour la mauvaise raison ici : on ne teste pas la
  # garde en fabriquant les données, on la teste en la heurtant (ISC-1081).
  def en_tant_que_patron
    precedent = Current.user
    Current.user = @patron
    Current.projets_ecrivables = nil
    yield
  ensure
    Current.user = precedent
    Current.projets_ecrivables = nil
  end

  def projet_avec_agenda(nom, access: "invite_only", **attrs)
    en_tant_que_patron do
      projet = Project.create!(hub: @hub, name: nom, kind: "circle", access: access,
                               creator: @patron, **attrs)
      projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @patron)
      projet
    end
  end

  def evenement(projet, titre:, starts_at: Date.current.noon, ends_at: nil, all_day: false,
                participants: [], organisateurs: [])
    en_tant_que_patron do
      rec = Recording.compose!(
        bucket: projet, creator: @patron,
        parent: projet.tools.find_by(kind: "schedule").root_recording,
        recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, all_day: all_day),
        title: titre
      )
      participants.each  { |u| rec.recordable.participants << u }
      organisateurs.each { |u| rec.recordable.organizers << u }
      rec
    end
  end

  def tache(projet, titre:, due_on: Date.current)
    en_tant_que_patron do
      set  = projet.install_tool!(kind: "todoset", name: "To-dos", creator: @patron).root_recording
      list = Recording.compose!(bucket: projet, creator: @patron, parent: set,
                                recordable: Todolist.new, title: "Liste #{titre}")
      Recording.compose!(bucket: projet, creator: @patron, parent: list,
                         recordable: Todo.new(due_on: due_on), title: titre)
    end
  end

  # ── ISC-1077 — le calendrier du hub montre tout le hub ──────────────────────

  test "ISC-1077 le stagiaire voit l'événement d'un projet invite_only dont il n'est pas membre" do
    evenement(@sien,      titre: "Taille des fruitiers")
    evenement(@collectif, titre: "Weekly Academy")

    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    assert_match "Taille des fruitiers", response.body
    assert_match "Weekly Academy", response.body,
      "c'est TOUTE la demande : la dynamique du collectif se voit, membre ou pas"
  end

  test "ISC-1077 la liste-filtre nomme les projets du hub, pas seulement les siens" do
    get calendar_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=calendar-project-filter]", text: /Stage maraichage/, count: 1
    assert_select "[data-testid=calendar-project-filter]", text: /Cursus 2026-2027/, count: 1
  end

  # Ce qui NE s'ouvre PAS. Chacun de ces états retirait déjà le projet de l'écran
  # avant #1171 ; l'ouverture ne les a pas emportés avec elle.
  #
  # RENVERSEMENT ASSUMÉ, #1273 (ISC-1335) : le projet ARCHIVÉ a quitté cette liste
  # et y est remplacé par son contraire, plus bas. Ce n'est pas un test qu'on
  # ajuste pour faire passer du code — c'est la décision de Michael du 2026-09-17,
  # explicitement prise CONTRE l'état que cette assertion gardait : « le calendrier
  # est l'historique, pas la liste des chantiers en cours ». Les trois autres
  # états, eux, n'ont pas bougé d'un iota.
  test "ISC-1077 un calendrier éteint, un gabarit et la corbeille restent absents" do
    eteint = projet_avec_agenda("Projet agenda eteint")
    en_tant_que_patron { eteint.tools.find_by(kind: "schedule").update!(enabled: false) }
    evenement(eteint, titre: "Evenement eteint")

    gabarit = projet_avec_agenda("Projet gabarit", is_template: true)
    evenement(gabarit, titre: "Evenement gabarit")

    corbeille = projet_avec_agenda("Projet corbeille")
    evenement(corbeille, titre: "Evenement corbeille")
    en_tant_que_patron { corbeille.update!(status: "trashed") }

    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    assert_no_match(/Evenement eteint/,    response.body)
    assert_no_match(/Evenement gabarit/,   response.body)
    assert_no_match(/Evenement corbeille/, response.body)
  end

  # ISC-1335 (#1273) — et le projet ARCHIVÉ, lui, RESTE. Le banc complet de la
  # décision vit dans `calendar_archived_projects_test.rb` ; cette ligne-ci est le
  # garde-fou posé là où l'ancienne règle vivait, pour que le prochain passage sur
  # ce fichier ne la remette pas en place par réflexe.
  test "ISC-1335 un projet archivé, lui, garde ses événements au calendrier" do
    archive = projet_avec_agenda("Projet archive", access: "all_access")
    evenement(archive, titre: "Evenement archive")
    en_tant_que_patron { archive.update!(status: "archived") }

    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    assert_match "Evenement archive", response.body,
      "archiver RANGE, ça ne JETTE pas — décision Michael, 2026-09-17"
  end

  # L'isolation inter-hubs est le point le plus sensible de l'issue : un
  # calendrier « de tout ce qui se passe » ne se passe QUE dans SON hub.
  test "ISC-1077 aucun événement d'un autre hub n'apparaît jamais" do
    ailleurs = en_tant_que_patron do
      projet = Project.create!(hub: hubs(:catalunya), name: "Projecte catala", kind: "circle",
                               access: "all_access", creator: @patron)
      projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @patron)
      Recording.compose!(bucket: projet, creator: @patron,
                         parent: projet.tools.find_by(kind: "schedule").root_recording,
                         recordable: ScheduleEntry.new(starts_at: Date.current.noon), title: "Reunio catalana")
      projet
    end

    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    assert_no_match(/Reunio catalana/, response.body)

    # Et le forçage par l'URL ne le ressuscite pas non plus : l'intersection se
    # fait sur `readable_projects`, qui est borné au hub courant.
    get calendar_path(view: "calendar", project_ids: [ ailleurs.id ], ancienne: 1)
    assert_response :success
    assert_no_match(/Reunio catalana/, response.body)
  end

  # #1382 (ISC-1477) — les pastilles de pôle sont les `Pole` du hub COURANT.
  # Un pôle d'un autre hub, forcé dans `poles[]`, n'ouvre rien, ne filtre rien,
  # et son libellé ne s'affiche pas — à l'écran comme dans le flux iCal.
  test "ISC-1477 un pôle d'un autre hub, forcé dans poles[], ne filtre rien et n'apparaît pas" do
    hubs(:catalunya).ensure_default_poles!
    @hub.ensure_default_poles!
    etranger = hubs(:catalunya).poles.find_by!(canonical_key: "academy")
    etranger.update!(label: "Academia catalana")
    academy = @hub.poles.find_by!(canonical_key: "academy")
    en_tant_que_patron { @collectif.update!(pole: academy) }
    evenement(@sien,      titre: "Taille des fruitiers")
    evenement(@collectif, titre: "Weekly Academy")

    get calendar_path(view: "calendar", poles: [ etranger.id ], ancienne: 1)
    assert_response :success
    assert_match "Taille des fruitiers", response.body
    assert_match "Weekly Academy", response.body
    pastilles = css_select("[data-testid=calendar-pole-pill]").map { |p| p["data-pole"] }
    assert_equal [ academy.id.to_s, "none" ], pastilles
    assert_no_match(/Academia catalana/, response.body)

    token = @stagiaire.signed_id(purpose: :calendar_feed)
    get calendar_feed_path(token: token, hub_id: @hub.id, poles: [ etranger.id ])
    assert_response :success
    assert_includes response.body, "Taille des fruitiers", "une clé d'un autre hub ne filtre pas le flux"
  end

  # ── ISC-1078 — ce qui me concerne se voit d'un coup d'œil ───────────────────

  test "ISC-1078 la puce d'un événement où je participe porte le marqueur, les autres non" do
    evenement(@collectif, titre: "Weekly Academy", participants: [ @stagiaire ])
    evenement(@collectif, titre: "Comite de pilotage")

    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    assert_select "[data-testid=cal-event]", 2
    # ISC-1407 (#1331) — la PASTILLE a quitté la case : anneau + fond + pastille
    # faisaient trois canaux pour une information, et le mois où presque tout est
    # à moi devenait uniformément prune. Le drapeau est toujours là, en
    # `data-mine` — c'est lui qu'on compte désormais. La pastille, elle, reste
    # sur les BANDEAUX (l'encre y est blanche sur fond coloré : aucun autre
    # marqueur n'y est possible) et sur l'agenda.
    assert_select "[data-testid=cal-event][data-mine=true]", 1,
      "un seul des deux me concerne — le marquage n'est pas un décor, il trie"
    assert_select "[data-testid=cal-event][data-mine=false]", 1
    assert_select "[data-testid=cal-event] [data-testid=cal-event-mine]", 0,
      "la pastille ne revient pas dans la case par la bande"
  end

  # #1379 (ISC-1464) — DÉCISION MICHAEL DU 2026-09-22 : « Teinte "à moi" = je
  # suis dans les PARTICIPANTS. Le filtre "Ce qui me concerne" garde sa
  # définition large (participant OU organisateur, ISC-1079). » Ce test disait
  # jusque-là « organiser suffit à teinter » (#746/#1171) ; la teinte et le
  # filtre se séparent volontairement. Organiser sans participer : pas de
  # teinte, MAIS l'événement reste dans « Ce qui me concerne ».
  test "ISC-1464 organiser sans participer ne teinte pas, mais reste dans « Ce qui me concerne »" do
    evenement(@collectif, titre: "Reunion que j'anime", organisateurs: [ @stagiaire ])

    get calendar_path(view: "calendar", ancienne: 1)
    assert_select "[data-testid=cal-event][data-mine=false]", 1, "organiser ne teinte pas (ISC-1464)"
    assert_select "[data-testid=cal-event][data-mine=true]", 0

    get calendar_path(view: "calendar", scope: "mine", ancienne: 1)
    assert_select "[data-testid=cal-event]", { text: /Reunion que j'anime/, count: 1 },
      "le filtre garde la définition large d'ISC-1079 — ne pas aligner les deux"
  end

  test "ISC-1078 le bandeau multi-jours porte le marqueur" do
    debut = Date.current.beginning_of_month + 8
    evenement(@collectif, titre: "Stage immersion", starts_at: debut.to_time,
              ends_at: (debut + 2).to_time, all_day: true, participants: [ @stagiaire ])
    evenement(@collectif, titre: "Chantier collectif", starts_at: debut.to_time,
              ends_at: (debut + 2).to_time, all_day: true)

    get calendar_path(view: "calendar", month: Date.current.strftime("%Y-%m"), ancienne: 1)
    assert_response :success
    assert_select "[data-testid=cal-event-span]", 2
    assert_select "[data-testid=cal-event-span] [data-testid=cal-event-mine]", 1
  end

  test "ISC-1078 la vue agenda porte le marqueur" do
    evenement(@collectif, titre: "Weekly Academy", participants: [ @stagiaire ])
    evenement(@collectif, titre: "Comite de pilotage")

    get calendar_path(view: "agenda", ancienne: 1)
    assert_response :success
    assert_select "[data-testid=agenda-event]", 2
    # #1379 (ISC-1468) — l'agenda du hub est fait de CARTES : le marqueur est
    # leur `data-mine` et leur fond teinté, plus une pastille.
    assert_select "[data-testid=agenda-event][data-mine=true]", 1
    assert_select "[data-testid=agenda-event][data-mine=false]", 1
  end

  # « Une seule définition, trois lecteurs » : le booléen est posé par le
  # constructeur d'items, pas recalculé dans chaque partial. On le lit donc là
  # où il est posé — sur l'item — plutôt que dans le HTML.
  test "ISC-1078 le drapeau mine est porté par l'item, pas par la vue" do
    mien  = evenement(@collectif, titre: "Weekly Academy", participants: [ @stagiaire ])
    autre = evenement(@collectif, titre: "Comite de pilotage")

    get calendar_path(view: "calendar", ancienne: 1)
    items = @controller.view_assigns["items_by_day"].values.flatten
    assert_equal true,  items.find { |i| i[:recording].id == mien.id }[:mine]
    assert_equal false, items.find { |i| i[:recording].id == autre.id }[:mine]
  end

  # ── ISC-1079 — filtrer sur ce qui me concerne ───────────────────────────────

  test "ISC-1079 scope=mine ne garde que mes événements, y compris hors de mes projets" do
    evenement(@collectif, titre: "Weekly Academy", participants: [ @stagiaire ])
    evenement(@collectif, titre: "Comite de pilotage")
    evenement(@sien,      titre: "Taille des fruitiers")

    get calendar_path(view: "calendar", scope: "everyone", ancienne: 1)
    assert_match "Weekly Academy",       response.body
    assert_match "Comite de pilotage",   response.body
    assert_match "Taille des fruitiers", response.body

    get calendar_path(view: "calendar", scope: "mine", ancienne: 1)
    assert_match "Weekly Academy", response.body,
      "« ce qui me concerne » traverse les projets — c'est la moitié de la demande"
    assert_no_match(/Comite de pilotage/,   response.body)
    assert_no_match(/Taille des fruitiers/, response.body)
  end

  # 2026-11-04 (Michael) — le scope n'est PLUS mémorisé : « par défaut le filtre
  # doit être sur Tout le collectif ». Il tient le temps d'une navigation (l'URL),
  # pas d'une visite à l'autre.
  test "le calendrier s'ouvre toujours sur « Tout le collectif », même après « Ce qui me concerne »" do
    evenement(@collectif, titre: "Comite de pilotage")

    get calendar_path(view: "calendar", scope: "mine", ancienne: 1)
    assert_no_match(/Comite de pilotage/, response.body)

    get calendar_path(view: "calendar", ancienne: 1)
    assert_equal "everyone", @controller.view_assigns["scope"]
    assert_match "Comite de pilotage", response.body
  end

  test "une préférence « mine » enregistrée avant ne filtre plus la vue" do
    @stagiaire.remember_view_preference!("general_scope", "mine")
    evenement(@collectif, titre: "Comite de pilotage")

    get calendar_path(view: "calendar", ancienne: 1)
    assert_equal "everyone", @controller.view_assigns["scope"]
    assert_match "Comite de pilotage", response.body
    assert_select "[data-testid=calendar-filtered-notice]", count: 0
  end

  test "une vue filtrée l'annonce, compte ce qu'elle cache et rend tout d'un clic" do
    evenement(@collectif, titre: "Weekly Academy", participants: [ @stagiaire ])
    evenement(@collectif, titre: "Comite de pilotage")
    evenement(@collectif, titre: "Taille des fruitiers")

    get calendar_path(view: "calendar", scope: "mine", ancienne: 1)
    assert_select "[data-testid=calendar-filtered-notice]" do
      assert_select "[data-testid=calendar-filtered-list]", text: "Ce qui me concerne"
      assert_select "[data-testid=calendar-filtered-hidden]", text: "(2 événements masqués ce mois-ci)"
      assert_select "a[data-testid=calendar-filtered-reset]", text: "Tout afficher"
    end
    lien = css_select("a[data-testid=calendar-filtered-reset]").first["href"]
    assert_includes lien, "scope=everyone"
    assert_includes lien, "ancienne=1", "« Tout afficher » reste sur la page v1 qu'on lit"

    get calendar_path(view: "calendar", q: "Taille", ancienne: 1)
    assert_select "[data-testid=calendar-filtered-list]", text: "Recherche « Taille »"
    assert_select "[data-testid=calendar-filtered-hidden]", text: "(2 événements masqués ce mois-ci)"
  end

  test "ISC-1079 les deux libellés disent le périmètre, en français d'après le design" do
    get calendar_path(ancienne: 1)
    assert_response :success
    assert_select "a", text: "Ce qui me concerne"
    assert_select "a", text: "Tout le collectif"
    assert_no_match(/Tout le monde/, response.body)
  end

  # #821 — « la semaine de Louis », désormais cross-projet : voir l'agenda de
  # quelqu'un ne dépend plus des projets qu'on partage avec lui.
  test "ISC-1079 le filtre par personne s'applique à tout le hub" do
    evenement(@collectif, titre: "Weekly Academy", participants: [ @patron ])
    evenement(@collectif, titre: "Comite de pilotage")

    get calendar_path(view: "calendar", person_id: @patron.id, ancienne: 1)
    assert_response :success
    assert_match "Weekly Academy", response.body
    assert_no_match(/Comite de pilotage/, response.body)
    assert_equal "everyone", @controller.view_assigns["scope"], "choisir une personne efface le scope"
  end

  # Deux `EXISTS` et non deux `JOIN` : une personne à la fois participante ET
  # organisatrice dupliquerait la ligne, et l'écran rendrait l'événement deux fois.
  test "ISC-1079 participant ET organisateur ne rend pas l'événement en double" do
    evenement(@collectif, titre: "Weekly Academy",
              participants: [ @stagiaire ], organisateurs: [ @stagiaire ])

    get calendar_path(view: "calendar", scope: "mine", ancienne: 1)
    assert_select "[data-testid=cal-event]", 1
  end

  # ── ISC-1080 — les tâches et le flux iCal ne s'élargissent pas ──────────────

  test "ISC-1080 aucune tâche d'un projet non accessible ne remonte au calendrier" do
    tache(@sien,      titre: "Arroser la pepiniere")
    tache(@collectif, titre: "Boucler le budget")

    get calendar_path(view: "calendar", show: "events_tasks", ancienne: 1)
    assert_response :success
    assert_match "Arroser la pepiniere", response.body
    assert_no_match(/Boucler le budget/, response.body,
      "un événement est un fait public du collectif ; une tâche est un engagement interne")

    get calendar_path(view: "calendar", show: "tasks", ancienne: 1)
    assert_no_match(/Boucler le budget/, response.body)
  end

  test "ISC-1080 le flux iCal n'exporte aucun événement d'un projet non accessible" do
    evenement(@sien,      titre: "Taille des fruitiers")
    evenement(@collectif, titre: "Weekly Academy")
    token = @stagiaire.signed_id(purpose: :calendar_feed)

    get calendar_feed_path(token: token, hub_id: @hub.id)
    assert_response :success
    assert_match "Taille des fruitiers", response.body
    assert_no_match(/Weekly Academy/, response.body,
      "un abonnement d'agenda n'est pas un écran qu'on parcourt — il reste sur accessible_to")
  end

  # L'écran s'élargit, la frontière d'écriture ne bouge pas : le composer ne
  # propose que les projets où l'on a le droit d'écrire.
  test "ISC-1080 le composer ne propose pas un projet qu'on ne fait que lire" do
    get new_calendar_event_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=target-project-select] option[value='#{@sien.id}']", 1
    assert_select "[data-testid=target-project-select] option[value='#{@collectif.id}']", 0
  end

  test "ISC-1080 forcer le projet cible d'une création ne contourne pas l'appartenance" do
    assert_no_difference -> { Recording.where(bucket: @collectif, recordable_type: "ScheduleEntry").count } do
      post calendar_events_path, params: {
        target_project_id: @collectif.id,
        schedule_entry: { title: "Reunion forcee", starts_at: Date.current.noon.to_s,
                          all_day: "0", recurrence: "none" }
      }
    end
    # Et le refus est PROPRE : la porte dit non (redirection + alerte), elle ne
    # laisse pas la garde du modèle lever une exception sur le chemin de rendu.
    assert_redirected_to new_calendar_event_path
  end

  # ── ISC-1081 — cliquer mène quelque part, et rien ne s'y écrit ──────────────

  test "ISC-1081 « Ajouter à mon agenda » reste disponible — c'est une lecture" do
    rec = evenement(@collectif, titre: "Weekly Academy")

    get ical_schedule_entry_path(rec)
    assert_response :success
    assert_match "BEGIN:VCALENDAR", response.body
  end

  test "ISC-1081 commenter un événement d'un projet non membre répond 403" do
    rec = evenement(@collectif, titre: "Weekly Academy")

    assert_no_difference -> { Comment.count } do
      post schedule_entry_comments_path(rec), params: { comment: { body: "Je passe" } }
    end
    assert_response :forbidden
  end
end
