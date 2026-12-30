class ActivityController < ApplicationController
  # #742 — le moteur du fil (filtre texte, jours, silences, repli par sujet) vit
  # désormais dans `ActivityDays`, partagé avec « Mon activité » de la My Bar.
  # Il était privé ici ; le second écran l'aurait recopié, et la règle du silence
  # — celle qui s'était déjà trompée de côté une fois — aurait divergé en silence.
  include ActivityDays
  # #802 — la pagination par curseur, partagée avec « Mon activité » et les rapports.
  include EventCursor

  before_action :require_hub
  before_action :load_filter_choices, except: :index

  # 2026-10-28 (Michael) — L'ESSENTIEL, lecture par défaut. « Quelqu'un qui
  # revient de vacances après 2 semaines » : ce qui a été publié, ce qui a eu
  # lieu, ce qui a été terminé, les heures prestées. Le reste (créations de
  # tâches, déplacements, réglages) vit dans le fil complet (`feed`).
  #
  # v2 : l'essentiel est refait en React (`/app/activity`, API
  # `GET /api/v1/my/hub/essentials`, `EssentielDeLaPeriode`). Cette adresse, encore
  # dans des signets, des e-mails et la barre v1, y redirige en gardant la période
  # et les filtres projet et personne.
  def index
    suite = params.permit(:period, :project_id, :person_id).to_h.compact_blank
    redirect_to [ "/app/activity", suite.to_query.presence ].compact.join("?")
  end

  # Le FIL COMPLET — l'ancienne lecture par défaut, intacte derrière « Voir tout le fil ».
  def feed
    # 1160 — filtre par projet (parité Basecamp) + groupement par jour côté vue.
    #
    # L'activité honore l'ACCÈS PROJET (décision Michael 2026-07-27) : jusqu'ici le
    # fil listait tous les projets du hub, si bien qu'un membre non-admin y voyait
    # passer l'activité d'un projet `invite_only` dont il n'est pas membre. Même
    # règle que partout ailleurs, enforcée en SQL par `Event.visible_to` (miroir de
    # `Recording.visible_to`, ISC-179/180).
    #
    # Le sélecteur de projets suit la même règle : proposer un projet dont on ne
    # verrait aucun événement serait un filtre qui ment.
    # #1030 — `includes(:pole)` : le sélecteur partagé pose une pastille à la
    # couleur du pôle devant chaque nom et groupe les options par pôle. Sans le
    # préchargement, un hub à quarante projets ferait quarante requêtes pour
    # dessiner un menu.
    #
    # Vitesse (2026-10-20) — la règle se lit en SQL (`accessible_to`) : le filtre
    # Ruby chargeait les membres projet par projet (110 requêtes sur un hub d'une
    # centaine de projets, admin compris, l'admin n'étant testé qu'en dernier).
    #
    # « Showing [All projects] by [Everyone] » — leur écran filtre par projet ET
    # par personne. On avait le projet seul, et le filtre par personne vivait
    # ailleurs, dans un rapport. Borné aux membres du hub : proposer quelqu'un
    # d'un autre hub serait un filtre qui ment, comme pour les projets.
    # (2026-10-28 — les deux listes sont posées par `load_filter_choices`, que
    # l'essentiel partage.)

    # « Filter… », le troisième filtre de leur ligne. C'est un filtre de VUE : il
    # réduit ce que l'écran montre. Il porte donc sur ce qu'on LIT dans une
    # ligne — le titre de l'objet, le nom du projet, celui de l'acteur — et pas
    # sur le corps des messages : ça, c'est la recherche globale, et confondre
    # les deux fait perdre sa place.
    #
    # Appliqué en SQL, AVANT la limite : filtré après coup, le champ n'aurait
    # cherché que dans les 100 dernières lignes et se serait tu sur le reste.
    #
    # #802 — `@project_id`, `@person_id` et `@q` sont posés par `filtered_scope`,
    # avec les autres filtres : ce que la vue affiche est exactement ce que la
    # requête a appliqué, et ce que le cadre suivant recevra.
    # #802 — le fil se lit par TRANCHES. Les filtres sont appliqués en SQL par
    # `filtered_scope`, la SEULE définition du fil : `page` la rappelle telle
    # quelle, sinon la suite serait celle d'un autre fil (et la première page
    # aurait l'air juste — le bug le plus discret de cette mécanique).
    @events = slice_of(filtered_scope)

    # #1030 — UNE seule lecture : le RÉSUMÉ. L'écran offrait « Frise | Résumé » ;
    # la frise y répétait, en moins lisible, ce que « Mon activité » raconte déjà
    # à la personne qui la lit, et la question qu'on pose à un fil de hub n'est
    # pas « qui a tapé quoi à 14 h 12 » mais « qu'est-ce qui a bougé ». Le
    # sélecteur de vue disparaît avec elle, et `?vue=frise` ne ressuscite rien :
    # le paramètre n'est plus lu.
    #
    # « Mon activité » GARDE sa frise — c'est un autre écran, servi par le même
    # moteur (`ActivityDays`) mais par sa propre vue (`my_activity/_timeline`).
    @next_cursor = next_event_cursor(@events, PAGE_LIMIT)
    @days = build_days(@events, fold_ancestors: true, pointages: pointages_de_la_tranche)
    # #1030 — la PERSONNE choisie, en objet : le sélecteur de personnes rend un
    # jeton (avatar, nom, e-mail), pas un identifiant. `filtered_scope` a déjà
    # validé `@person_id` contre les membres du hub — on ne le revalide pas ici.
    @person = @people.detect { |u| u.id.to_s == @person_id.to_s } if @person_id
    @next_url = @next_cursor && activity_page_path(event_cursor_params(@next_cursor, feed_filters))
  end

  # #802 — LA TRANCHE SUIVANTE. Rendue dans le cadre paresseux que la tranche
  # précédente a posé : Turbo le charge quand il approche de l'écran, cette action
  # rend ses journées PUIS son propre cadre suivant. Défilement continu, aucun
  # JavaScript maison — et le fil reste atteignable sans JS, le cadre portant une
  # URL qui est une page à part entière.
  def page
    @events = slice_of(after_event_cursor(filtered_scope))
    @next_cursor = next_event_cursor(@events, PAGE_LIMIT)
    @days = build_days(@events, fold_ancestors: true, pointages: pointages_de_la_tranche)
    # `continuation` : la première journée de cette tranche est-elle la MÊME que
    # la dernière de la précédente ? Si oui, son étiquette est omise — « 12 août »
    # deux fois de suite se lirait comme deux journées (AC 4).
    @continuation = continuation_of?(@days)
    @next_url = @next_cursor && activity_page_path(event_cursor_params(@next_cursor, feed_filters))
    @frame_id = "activite-suite-#{params[:cursor_id]}"
    render "activity/page", layout: false
  end

  private

  PAGE_LIMIT = 100

  def load_filter_choices
    return if action_name == "page"

    @projects = Project.accessible_to(Current.user, current_hub).active.where(is_template: false)
                       .includes(:pole).to_a.sort_by(&:name)
    @people = current_hub.users.par_nom
  end

  # ISC-908 (#1038) — l'ordre, les préchargements et le plafond vivent avec le
  # moteur (`ActivityDays#activity_slice`) : la page d'un projet rend la même
  # tranche, et deux définitions auraient divergé au premier préchargement ajouté.
  def slice_of(scope)
    activity_slice(scope, limit: PAGE_LIMIT)
  end

  # LE fil, filtres compris — une seule définition, deux appelants (`index` et
  # `page`). Elle pose aussi `@project_id` / `@person_id` / `@q`, que les deux
  # actions repassent ensuite au cadre suivant : les filtres validés ICI sont
  # exactement ceux que la suite recevra.
  #
  # La personne est validée contre les membres du hub — proposer (ou honorer) un
  # `person_id` d'ailleurs serait un filtre qui ment. Ce n'est pas une garde
  # d'accès : `Event.visible_to` borne déjà au hub et à l'accès projet.
  def filtered_scope
    @project_id = params[:project_id].presence
    @person_id = params[:person_id].presence
    @person_id = nil unless @person_id && current_hub.users.exists?(id: @person_id)
    @q = params[:q].to_s.strip

    # ISC-908 (#1038) — le SQL du fil vit avec le moteur (`ActivityDays`) : la
    # page d'un projet le rappelle avec `project_id:` posé en dur. Ce qui reste
    # ici est ce qui est propre à CET écran — lire et valider les paramètres.
    activity_feed_scope(hub: current_hub, project_id: @project_id, person_id: @person_id, q: @q)
  end

  def feed_filters
    { project_id: @project_id, person_id: @person_id, q: @q }
  end

  # ISC-884/885 (#1033) — LE POINTAGE DE CETTE TRANCHE, et le point technique le
  # plus délicat de l'issue : le fil se lit par tranches de 100 événements
  # (curseur `(created_at, id)`), alors qu'une journée pointée n'a pas
  # d'événement à quoi s'accrocher. Sans borne, chaque tranche rendrait TOUT
  # l'historique de pointage ; avec une mauvaise borne, une journée tombe dans
  # le trou entre deux tranches, ou s'affiche deux fois.
  #
  # LA FENÊTRE DE LA TRANCHE, exactement :
  #
  #   · en HAUT  — la première tranche n'a pas de borne (des heures pointées
  #     aujourd'hui doivent se voir même si le dernier événement date d'hier) ;
  #     une tranche suivante est bornée par `after_day`, LE JOUR DU CURSEUR,
  #     c'est-à-dire le jour du dernier événement de la tranche précédente. Pas
  #     par le jour de son propre premier événement : entre les deux il peut y
  #     avoir des jours SANS événement mais AVEC des heures, et ceux-là
  #     tomberaient dans le trou.
  #   · en BAS   — le jour du dernier événement de la tranche, sauf sur la
  #     DERNIÈRE tranche (pas de curseur suivant), qui n'a pas de borne basse :
  #     les heures plus anciennes que le plus vieil événement du hub doivent
  #     bien se lire quelque part.
  #
  # LE DOUBLON DE FRONTIÈRE est réglé ailleurs, et une seule fois : une journée
  # à cheval sur deux tranches est rendue en CONTINUATION dans la seconde, et la
  # vue omet alors son encart comme elle omet déjà son étiquette et son compte
  # de personnes actives (`activity/_days`). Même règle, même raison — une
  # tranche ne raconte que sa part de la journée.
  #
  # LE FILTRE TEXTE ÉTEINT L'ENCART, et c'est un choix. `FILTER_SQL` cherche
  # dans le titre d'un objet touché, le nom du projet, le nom de l'acteur ; un
  # pointage n'a pas d'objet touché. Rendre le total d'un jour sous un filtre
  # textuel afficherait un « total de la journée » qui n'en est pas un — un
  # nombre qui ment. Le fil filtré par un terme est un résultat de recherche,
  # pas le compte d'une journée : il n'y a alors ni encart, ni journée née d'un
  # pointage. Les filtres PROJET et PERSONNE, eux, réduisent l'encart — un fil
  # borné à une personne qui afficherait les heures de tout le monde mentirait
  # dans l'autre sens.
  # ISC-908 (#1038) — le calcul lui-même a rejoint le moteur partagé
  # (`ActivityDays#activity_pointages`), pour que la page d'un projet borne sa
  # fenêtre de tranche EXACTEMENT comme cet écran. Le raisonnement ci-dessus
  # reste ici : c'est ici qu'il a été écrit, et il n'a pas de second auteur.
  def pointages_de_la_tranche
    activity_pointages(@events, @next_cursor, hub: current_hub,
                       person: @person_id, project: @project_id, q: @q)
  end
end
