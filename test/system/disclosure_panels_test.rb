require "application_system_test_case"

# ISC-991→993 (#1073) — LA RÈGLE DE FERMETURE D'UN PANNEAU, GELÉE AU DOM.
#
# `motion/panneaux.css` ferme un disclosure en visant son panneau. Le combinateur
# employé décide de tout : un DESCENDANT referme aussi les panneaux imbriqués
# plus bas dans le sous-arbre — c'est-à-dire ceux d'AUTRES disclosures, que leur
# propre contrôleur vient peut-être d'ouvrir. Un ENFANT DIRECT (`>`) ne ferme que
# le sien.
#
# Ce banc tient les deux moitiés de la démonstration :
#   1. le `>` est LÉGITIME — chacun des 16 panneaux du dépôt est bien enfant
#      direct de son `[data-controller~="disclosure"]`, et chaque
#      `.tn-acc-panel-inner` enfant direct de son `.tn-acc-panel`. Mesuré au DOM,
#      écran par écran, pas en comptant des lignes dans les fichiers ERB ;
#   2. le `>` est NÉCESSAIRE — un panneau ouvert sous un disclosure fermé est
#      réellement visible : `visibility` calculée, hauteur rendue, et
#      `elementFromPoint` qui retombe dedans. Ces trois mesures sont rouges sur
#      le commit de base.
#
# La sonde ne se contente pas d'`assert_selector` : les nœuds d'un panneau rogné
# sont là, hauts de 36 px pour Capybara en `visible: :all`, et seule une mesure de
# ce que le navigateur CALCULE attrape le rognage (même piège que #1053).
class DisclosurePanelsTest < ApplicationSystemTestCase
  # Les 16 points d'appel, par fichier de vue. Le cliquet : si un 17e panneau
  # apparaît, ce banc échoue tant que son écran n'est pas venu se faire mesurer
  # ci-dessous — le `>` de `motion/panneaux.css` n'est vrai que tant que la liste
  # l'est.
  FICHIERS_A_PANNEAU = %w[
    app/views/academio/experience_slots/index.html.erb
    app/views/academio/experience_trainers/index.html.erb
    app/views/academio/ideas/index.html.erb
    app/views/academio/locations/index.html.erb
    app/views/academio/promo_codes/index.html.erb
    app/views/academio/tasks/index.html.erb
    app/views/my_tasks/_quick_add.html.erb
    app/views/participant_lists/_participant_row.html.erb
    app/views/participant_lists/_payment_plan.html.erb
    app/views/participant_lists/overviews/_field.html.erb
    app/views/participant_lists/overviews/show.html.erb
    app/views/participant_lists/show.html.erb
    app/views/participant_lists/tasks/show.html.erb
    app/views/participant_lists/training_packs/_pack.html.erb
    app/views/schedule_entries/agenda_items/_description_field.html.erb
    app/views/schedule_entries/agenda_items/_section.html.erb
    app/views/schedule_entries/agenda_proposals/_section.html.erb
    app/views/schedule_entries/last_times/_section.html.erb
    app/views/schedule_entries/meeting_actions/_composer.html.erb
    app/views/schedule_entries/meeting_actions/_section.html.erb
    app/views/schedule_entries/meeting_notes/_section.html.erb
    app/views/schedule_entries/minutes/_section.html.erb
    app/views/schedule_entries/timesheets/_section.html.erb
    app/views/schedule_entries/transcripts/_section.html.erb
    app/views/todosets/_new_list_form.html.erb
    app/views/training_documents/_document.html.erb
    app/views/training_documents/index.html.erb
    app/views/trainings/edit.html.erb
  ].freeze

  # `participant_lists/show` en porte trois à lui seul, `minutes/_section` deux
  # (la section repliable ET l'éditeur de compte rendu manuel, ISC-1034) :
  # 19 fichiers, 24 panneaux.
  #
  # #1254 en a ajouté un : le champ DESCRIPTIF d'un point d'ordre du jour
  # (`agenda_items/_description_field`), replié par défaut, partagé par le
  # formulaire d'ajout et l'édition inline. Un seul fichier pour les deux
  # surfaces — c'est aussi ce qui garde ce compte lisible.
  #
  # #1113 en a ajouté sept : les six sections repliables de la page de réunion
  # (« la dernière fois », ordre du jour, notes de séance, transcript, compte
  # rendu, tri des actions) et l'éditeur de compte rendu manuel. C'est exactement
  # ce que le cliquet demande — venir se faire mesurer avant d'exister.
  # Retouche Michael (2026-09-21) : l'ordre du jour ne se replie plus — 23.
  # ISC-1457 — « Heures pointées » sur la fiche d'un événement en ajoute un : 24.
  # ISC-1576 — « Proposer un point », sous l'ordre du jour, en ajoute un : 25.
  # 2026-10-07 — « Ajouter un tarif » passe de la page de la formation à ses
  # Réglages (`trainings/edit`) : un fichier de plus, même compte. Et les codes
  # promo (#1471, `academio/promo_codes/index`) en ajoutent un : 26.
  # 2026-10-28 — les congés scolaires partent aux Paramètres du hub, où le
  # formulaire reste ouvert (`academio/holidays/index` disparaît) : 25.
  # 2026-11-29 : le cliquet avait pris du retard sur un mois de lentille
  # Academy. Partis : le menu Réglages de la barre Academy (`academio/_nav`),
  # le formulaire replié des types d'activité, et le formulaire « Nouvelle
  # liste » de `todosets/show` (devenu le partial `todosets/_new_list_form`).
  # Arrivés : les créneaux et animateurs de l'Expérience, les tâches Academy
  # (ajout + nouvelle liste), l'ajout rapide de « Mes tâches », l'échéancier
  # d'un inscrit (`_payment_plan`), la fiche « L'essentiel » d'une session
  # (`overviews/show` + un par champ) et ses tâches : 31.
  NOMBRE_DE_PANNEAUX = 31

  # Le déclencheur de chaque panneau — c'est par lui qu'on le nomme au DOM, et la
  # liste dit ce que le balayage doit avoir rencontré.
  DECLENCHEURS = %w[
    academio-task-add
    add-category
    add-session-task
    agenda-add-toggle
    agenda-description-toggle
    collect-toggle
    document-rename
    enroll-toggle
    event-timesheets-toggle
    last-time-toggle
    meeting-actions-add-toggle
    meeting-actions-toggle
    meeting-minutes-toggle
    meeting-minutes-write-manual
    meeting-notes-section-toggle
    meeting-notes-toggle
    meeting-transcript-toggle
    new-document
    new-experience-slot
    new-experience-trainer
    new-idea
    new-location
    new-pack
    pack-edit-toggle
    plan-edit-toggle
    proposal-add-toggle
    sheet-note-edit
    todoset-new-list
  ].freeze

  # Le relevé d'un écran : pour CHAQUE disclosure de la page, son panneau (au sens
  # de Stimulus — celui que SON contrôleur pilote, pas celui d'un disclosure
  # imbriqué), et s'il en est bien l'enfant direct. Les déclencheurs se comptent à
  # part, à l'échelle du DOCUMENT : sous une lentille, `shared/_interface_header`
  # DÉLÈGUE les actions de page à la barre permanente (#577), que le layout rend
  # HORS du `[data-controller~="disclosure"]` — le bouton n'est donc pas toujours
  # dans son propre disclosure.
  # #1113 — DEUX CORRECTIFS DE SONDE, tous deux dans le sens de la sévérité.
  #
  # 1. `[data-controller~="disclosure"]`, jamais `=`. Stimulus définit
  #    `data-controller` comme une LISTE ; un élément qui porte deux contrôleurs
  #    (`"agenda-current disclosure"`) échappait entièrement au balayage — et à
  #    `motion/panneaux.css`, qui lisait le même sélecteur strict. Le `~=` ne
  #    peut qu'ajouter des éléments à mesurer.
  # 2. Les `.tn-acc-panel-inner` se comptent PAR PANNEAU, comme les panneaux se
  #    comptent déjà par disclosure (`aMoi`). Sans ça, un panneau qui en contient
  #    un autre (une section repliable qui contient un formulaire replié — le cas
  #    exact de #1113) comptait l'`inner` du voisin dans son propre total et se
  #    déclarait fautif à tort.
  RELEVE = <<~JS.freeze
    (() => {
      const panneaux = Array.from(document.querySelectorAll('[data-controller~="disclosure"]')).map((el) => {
        const aMoi = (n) => n.closest('[data-controller~="disclosure"]') === el
        const panneau = Array.from(el.querySelectorAll('[data-disclosure-target="panel"]')).find(aMoi)
        const accordeon = panneau && panneau.classList.contains('tn-acc-panel')
        const miens = accordeon
          ? Array.from(panneau.querySelectorAll('.tn-acc-panel-inner')).filter((n) => n.closest('.tn-acc-panel') === panneau)
          : []
        return {
          nom: (el.dataset.testid || '') + '/' + String(el.className).slice(0, 24),
          panneau: !!panneau,
          direct: panneau ? panneau.parentElement === el : false,
          parent: panneau ? panneau.parentElement.tagName + '.' + String(panneau.parentElement.className).slice(0, 40) : null,
          interneDirect: accordeon
            ? panneau.querySelectorAll(':scope > .tn-acc-panel-inner').length === miens.length
            : null
        }
      })
      // Les boutons d'en-tête de lentille vivent HORS de leur disclosure (barre
      // permanente, #577) : ils passent par `disclosure-trigger` (outlet).
      const declencheurs = Array.from(document.querySelectorAll('[data-action*="disclosure#"][data-testid], [data-action*="disclosure-trigger#"][data-testid]'))
        .map((n) => n.dataset.testid)
      return { panneaux: panneaux, declencheurs: declencheurs }
    })()
  JS

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    # ── L'activité de formation : trois panneaux sur sa page, plus un par pack et
    # un par personne inscrite.
    @activity = @hub.projects.create!(name: "Cursus forêt-jardin 2026", kind: "academy", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.participant_list_root(creator: @user)
    @categorie = composer(ParticipantCategory.new(label: "Plein", price_cents: 25_000), "Plein")
    @pack = composer(TrainingPack.new(name: "Pack duo", price_cents: 35_000, deposit_cents: 0), "Pack duo")
    @pack.recordable.training_pack_items.create!(participant_category: @categorie.recordable, quantity: 2)
    contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin")
    inscrit = composer(Participant.new(contact: contact, status: "registered", source: "manual"), contact.display_name)
    # Un échéancier posé : son éditeur se replie alors dans un panneau.
    PaymentPlan.create!(participant: inscrit.recordable)

    # ── Semisto Experience : un type coché, sans quoi l'écran des dates n'offre
    # pas son formulaire (il dit où cocher le type).
    @hub.training_types.create!(name: "Semisto Experience", experience: true)
    # Les tâches de la session : leur outil installé, l'écran offre l'ajout.
    Academio::SessionTasks.todoset!(@activity, creator: @user)

    # ── Un document de formation : la sous-page en porte un + un par ligne.
    doc = TrainingDocument.new(name: "Plan d'accès", uploaded_by: "team", uploaded_at: Time.current)
    doc.file.attach(io: File.open(file_fixture("sample.txt")), filename: "sample.txt", content_type: "text/plain")
    Recording.compose!(bucket: @activity, creator: @user, recordable: doc, title: doc.name)

    # ── Un projet ordinaire : les to-dos et l'événement (ODJ, notes, actions).
    @projet = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @user)
    @projet.project_memberships.create!(user: @user)
    @todoset = @projet.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    agenda = @projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    @evenement = Recording.compose!(bucket: @projet, creator: @user, parent: agenda,
                                    recordable: ScheduleEntry.new(starts_at: 7.days.from_now.change(hour: 9),
                                                                  ends_at: 7.days.from_now.change(hour: 17)),
                                    title: "Semisto Day — automne")
    @evenement.recordable.designate_organizers!([ @user.id ])

    # ── #1113 — LA RÉUNION TERMINÉE. La page d'événement porte six sections
    # repliables, mais elles ne se rendent pas toutes dans la même saison : « la
    # dernière fois », le transcript et le compte rendu n'existent qu'APRÈS.
    # Sans cet écran-là, quatre des sept panneaux neufs n'auraient jamais été
    # mesurés et le cliquet des déclencheurs mentirait.
    type = @hub.meeting_types.create!(name: "Semisto Day")
    precedente = evenement_de_reunion!("Semisto Day — été", 40.days.ago, type)
    precedente.update!(meeting_started_at: 40.days.ago, meeting_ended_at: 40.days.ago + 2.hours,
                       minutes: "<p>Le devis d'irrigation est signé.</p>")
    @termine = evenement_de_reunion!("Semisto Day — automne", 2.days.ago, type)
    @termine.update!(meeting_started_at: 2.days.ago, meeting_ended_at: 2.days.ago + 3.hours,
                     minutes: "<p>Trois décisions.</p>")
    MeetingTranscript.create!(schedule_entry: @termine, created_by: @user, status: "ready")
    # « Heures pointées » : sur une réunion TERMINÉE, la section ne garde que les
    # lignes PRÉSUMÉES (retour Michael 2026-10-26) et ne se rend pas sans elles.
    # Une ligne du même projet, le même jour, sans rattachement.
    Recording.compose!(bucket: @projet, creator: @user, parent: nil, title: "temps",
                       recordable: Timesheet.new(user: @user, hours: 2, billable: false,
                                                 worked_on: @termine.group_timesheet_day))
  end

  def evenement_de_reunion!(titre, quand, type)
    agenda = @projet.tools.find_by(kind: "schedule")&.root_recording ||
             @projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    entry = Recording.compose!(bucket: @projet, creator: @user, parent: agenda,
                               recordable: ScheduleEntry.new(starts_at: quand, ends_at: quand + 3.hours,
                                                             meeting_type: type),
                               title: titre).recordable
    entry.designate_organizers!([ @user.id ])
    entry
  end

  test "les 16 panneaux du dépôt sont enfants directs de leur disclosure" do
    # ── Le cliquet de source : la liste des écrans à mesurer est-elle encore
    # complète ? (Un panneau ajouté ailleurs échapperait au balayage DOM.)
    #
    # Les COMMENTAIRES ERB sont retirés avant de compter : plusieurs vues citent
    # le sélecteur dans une note d'explication, et `todosets/show` a fait rougir ce
    # cliquet pour une phrase, pas pour un panneau.
    racine = Rails.root
    sans_commentaires = lambda { |chemin| File.read(chemin).gsub(/<%#.*?%>/m, "") }
    fichiers = Dir.glob(racine.join("app/views/**/*.erb")).select do |f|
      sans_commentaires.call(f).include?('data-disclosure-target="panel"')
    end.map { |f| Pathname.new(f).relative_path_from(racine).to_s }.sort
    assert_equal FICHIERS_A_PANNEAU.sort, fichiers,
                 "un panneau `disclosure` est apparu (ou a disparu) : ajoute son écran au balayage ci-dessous"
    total = fichiers.sum { |f| sans_commentaires.call(racine.join(f)).scan('data-disclosure-target="panel"').size }
    assert_equal NOMBRE_DE_PANNEAUX, total

    sign_in_as @user

    # Chaque écran avec le NOMBRE de panneaux qu'il doit rendre : c'est ce compte
    # qui rattache le balayage DOM aux 16 points d'appel. Un partial qui cesserait
    # de se rendre ferait tomber le compte de son écran, et le banc le dirait —
    # sans quoi « tous les panneaux vus sont directs » se satisferait d'une page
    # vide.
    ecrans = [
      [ "academio/ideas — formulaire", academio_ideas_path, 1 ],
      [ "academio/locations — formulaire", academio_locations_path, 1 ],
      [ "academio/promo_codes — formulaire", academio_promo_codes_path, 1 ],
      # 2026-10-07 — le tarif a quitté la page de la formation : un prix de base se
      # règle dans les Réglages, où « Autres tarifs » garde son formulaire replié.
      # Le même jour, les packs l'ont suivi : ils se règlent sous le prix.
      [ "participant_lists#show — inscription + 1 ligne + son échéancier",
        participant_list_path(@list), 3 ],
      [ "trainings#edit — autres tarifs + section packs + 1 pack", edit_project_training_path(@activity), 3 ],
      [ "training_documents#index — dépôt + 1 ligne", participant_list_documents_path(@list), 2 ],
      [ "todosets#show — nouvelle liste", todoset_path(@todoset), 1 ],
      [ "academio/experience_slots — nouveau créneau", academio_experience_slots_path, 1 ],
      [ "academio/experience_trainers — nouvel animateur", academio_experience_trainers_path, 1 ],
      # Une « Nouvelle liste » par session listée : aucune ne l'est ici, et le
      # formulaire partagé `todosets/_new_list_form` se mesure sur todosets#show.
      [ "academio/tasks — ajout", academio_tasks_path, 1 ],
      [ "my_tasks#index — ajout rapide", my_tasks_path, 1 ],
      [ "participant_lists/overviews#show — la note + ses huit champs", participant_list_overview_path(@list), 9 ],
      [ "participant_lists/tasks#show — ajout", participant_list_tasks_path(@list), 1 ],
      # AVANT la réunion : ODJ (section + ajout), notes (section + « Mes notes »),
      # tri des actions (section + ajout). Ni « la dernière fois », ni transcript,
      # ni compte rendu — ils n'ont pas encore d'objet.
      # #1254 — un panneau de plus sur les deux écrans : le descriptif replié du
      # formulaire d'AJOUT de l'ODJ (l'édition inline, elle, n'est pas ouverte ici).
      # Retouche Michael (2026-09-21) : la SECTION de l'ODJ ne se replie plus —
      # un panneau de moins sur les deux écrans (son formulaire d'ajout, lui,
      # se replie toujours).
      # ISC-1576 — et « Proposer un point » (les propositions, sous l'ODJ) sur l'écran
      # AVANT seulement : une réunion terminée ne reçoit plus de proposition
      # (décision Michael du 2026-09-29), l'écran « après » garde donc ses 11.
      [ "schedule_entries#show (avant) — ODJ + notes + actions, sections et formulaires",
        schedule_entry_path(@evenement), 7 ],
      # APRÈS : les quatre précédentes plus « la dernière fois », le transcript,
      # le compte rendu (section + éditeur manuel).
      # ISC-1457 — … plus « Heures pointées », qui se rend même VIDE dès que
      # l'événement est PASSÉ. L'écran « avant » ne la porte pas : sur un
      # événement à venir sans ligne, la section ne se rend pas du tout.
      [ "schedule_entries#show (après) — les cinq sections repliables + leurs formulaires",
        schedule_entry_path(@termine.recording), 11 ]
    ]

    vus = []
    ecrans.each do |nom, chemin, attendus|
      visit chemin
      assert_selector "[data-controller~=disclosure]", visible: :all, minimum: 1
      releve = page.evaluate_script(RELEVE)
      panneaux = releve["panneaux"]
      assert_equal attendus, panneaux.size,
                   "#{nom} — nombre de disclosures inattendu : #{panneaux.map { |d| d['nom'] }.inspect}"
      panneaux.each do |d|
        assert d["panneau"], "#{nom} — un disclosure sans panneau : #{d.inspect}"
        assert d["direct"],
               "#{nom} — le panneau de #{d['nom'].inspect} n'est PAS enfant direct de son disclosure " \
               "(parent : #{d['parent']}). Le `>` de motion/panneaux.css ne le fermerait plus."
        assert d["interneDirect"] != false,
               "#{nom} — un `.tn-acc-panel-inner` de #{d['nom'].inspect} n'est pas enfant direct de son panneau"
      end
      vus.concat(releve["declencheurs"])
    end

    assert_empty DECLENCHEURS - vus.uniq,
                 "le balayage n'a pas rencontré tous les déclencheurs attendus (vus : #{vus.uniq.sort.inspect})"
  end

  test "un disclosure fermé ne referme que SON panneau" do
    sign_in_as @user
    visit edit_project_training_path(@activity)
    assert_selector "[data-testid=pack-edit-toggle]"

    # La section « Packs » est un disclosure REPLIÉ (son panneau est le formulaire
    # « Nouveau pack ») qui CONTIENT la liste des packs — donc le disclosure
    # d'édition de chaque pack. C'est l'emboîtement exact du défaut.
    assert_equal "false", ouverture("[data-testid=activity-packs]"),
                 "la section des packs doit être repliée : sans ça, le banc ne prouve rien"

    js_click("[data-testid=pack-edit-toggle]")

    mesure = page.evaluate_script(<<~JS)
      (() => {
        const btn = document.querySelector('[data-testid=pack-edit-toggle]')
        const enfant = btn.closest('[data-controller~="disclosure"]')
        const parent = document.querySelector('[data-testid=activity-packs]')
        const pan = enfant.querySelector(':scope > [data-disclosure-target="panel"]')
        pan.scrollIntoView({ block: 'center' })
        const cs = getComputedStyle(pan)
        const r = pan.getBoundingClientRect()
        const cible = document.elementFromPoint(r.left + Math.min(r.width / 2, 120), r.top + 8)
        return {
          openEnfant: enfant.getAttribute('data-disclosure-open-value'),
          openParent: parent.getAttribute('data-disclosure-open-value'),
          matchFermeAncetre: pan.matches('[data-controller~="disclosure"][data-disclosure-open-value="false"] .tn-acc-panel'),
          visibility: cs.visibility,
          rows: cs.gridTemplateRows,
          hauteur: Math.round(r.height),
          inert: pan.inert,
          elementFromPoint: cible ? (cible.tagName + '.' + String(cible.className).slice(0, 30)) : 'null',
          dansLePanneau: cible ? pan.contains(cible) : false
        }
      })()
    JS

    assert_equal "true", mesure["openEnfant"], "le contrôleur du pack n'a pas ouvert son panneau"
    assert_equal "false", mesure["openParent"], "la section ne devait PAS s'ouvrir : le contournement absurde est justement celui-là"
    # Le panneau matche ENCORE le vieux sélecteur descendant de son ancêtre fermé —
    # c'est bien le même DOM qui rendait le défaut, seule la règle CSS a changé.
    assert mesure["matchFermeAncetre"],
           "l'emboîtement a disparu du balisage : ce banc ne prouve plus rien, refais-le sur un vrai cas imbriqué"
    assert_equal false, mesure["inert"], "le panneau ouvert reste inaccessible au clavier"
    assert_equal "visible", mesure["visibility"],
                 "panneau ouvert mais CALCULÉ invisible — un disclosure fermé referme ses enfants (mesure : #{mesure.inspect})"
    assert_operator mesure["hauteur"], :>, 0,
                    "panneau ouvert de hauteur nulle (rows: #{mesure['rows']})"
    assert mesure["dansLePanneau"],
           "le point du panneau retombe sur #{mesure['elementFromPoint']} : rien n'y est cliquable"
  end

  private

  def composer(recordable, titre)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list, recordable: recordable, title: titre)
  end

  def ouverture(selecteur)
    page.evaluate_script("document.querySelector(#{selecteur.to_json}).getAttribute('data-disclosure-open-value')")
  end
end
