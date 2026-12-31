class CalendarController < ApplicationController
  include ScheduleEntryComposition
  include CalendarBands

  allow_unauthenticated_access only: :ical
  before_action :require_hub, except: :ical

  SCOPES = %w[everyone mine].freeze
  # #821 — trois lectures, pas deux : « Événements », « Tâches » et les deux
  # ensemble. Il manquait la lecture « tâches seules » — celle qu'on ouvre pour
  # voir ce qui est DÛ, sans les réunions par-dessus.
  SHOWS  = %w[events tasks events_tasks].freeze

  # #1382 (ISC-1477) — la clé de filtre des projets SANS pôle : la pastille
  # « Transversal », toujours la dernière. Les autres clés sont les
  # identifiants des `Pole` (en texte, comme ils voyagent dans l'URL).
  CROSS_CUTTING = "none"

  # #1379 (ISC-1466) — « Plus tard » : quatre entrées au plus. La colonne « À
  # venir » annonce ce qui arrive, elle ne remplace pas l'agenda.
  UPCOMING_LATER_LIMIT = 4
  # Plafond de sûreté des deux premiers groupes (« Cette semaine » / « Semaine
  # prochaine ») : quinze jours d'événements, jamais tout le hub.
  UPCOMING_NEAR_LIMIT = 40

  # General (hub-wide) calendar — a month grid aggregating Schedule entries (and,
  # optionally, dated to-dos) across every project the user can access. Mirrors
  # Basecamp 5's global Calendar (article 1120). ISC-49..56.
  def index
    return if redirects_calendar_to_react

    @month        = parse_month(params[:month])
    # ISC-1079 (#1171) — le scope se sauve, par utilisateur, exactement comme le
    # choix Événements/Tâches (ISC-163). « Ce qui me concerne » est une posture de
    # lecture, pas un paramètre d'URL qu'on repose à chaque visite.
    #
    # 2026-11-04 (Michael) — PLUS MÉMORISÉ : le calendrier s'ouvre TOUJOURS sur
    # « Tout le collectif ». Mémorisé, « Ce qui me concerne » restait posé des
    # semaines plus tard et cachait des séances qu'on cherchait (les immersions
    # jardin-forêt, organisées par un autre). Le choix tient le temps d'une
    # navigation (il voyage dans l'URL, comme les pôles), pas d'une visite.
    @scope        = SCOPES.include?(params[:scope]) ? params[:scope] : "everyone"
    # ISC-163 — même règle que le calendrier de projet : le choix se sauve, par
    # utilisateur. La clé est « general » — on peut vouloir les tâches sur le
    # calendrier d'un chantier et pas sur celui du hub. (Le flux iCal, lui, ne
    # touche à rien : un abonnement n'est pas une préférence d'écran.)
    @show         = remembered_show("general")
    # Calendrier/Agenda (G2) — même défaut que le calendrier de projet, lu au même
    # endroit (CalendarBands::DEFAULT_CALENDAR_VIEW). Défaut GRILLE mensuelle
    # depuis #769 — divergence assumée vs VISUAL-SPEC §12, décision Michael.
    @view         = calendar_view
    @query        = params[:q].to_s.strip
    @only_starred = params[:starred].present?

    # #821 — « la semaine de Louis ». Le calendrier ne savait dire que « moi » ou
    # « tout le monde » ; voir l'agenda de quelqu'un d'autre obligeait à passer par
    # le rapport d'assignations, qui ne montre pas les événements.
    #
    # Les deux commandes ne se disputent pas : choisir une personne efface le
    # scope, choisir Moi/Tout le monde efface la personne (les liens de la vue le
    # font). « Moi » n'est que le raccourci de « la personne qui regarde » — un
    # seul filtre, deux portes.
    @people    = current_hub.users.by_name
    @person_id = filtered_person_id
    @scope     = "everyone" if @person_id
    @filter_user_id = @person_id || (Current.user.id if @scope == "mine")

    @projects             = readable_projects
    @starred_ids          = starred_project_ids
    # #1379 (ISC-1462) — LE FILTRE PAR PÔLE remplace, dans la barre, le bouton
    # « Calendriers (N) » et sa modale de 147 cases. Il se combine par
    # INTERSECTION avec `project_ids` et `starred` — trois filtres, un seul
    # ensemble d'ids.
    #
    # #1382 (ISC-1477) — et le pôle est le VRAI pôle (`Pole`, `projects.pole_id`),
    # plus le type du projet. `poles[]` liste les pôles ALLUMÉS (identifiants,
    # et `none` pour « Transversal ») ; aucun (ou tous) = tous. `kinds[]` n'est
    # plus lu : une URL qui le porte encore affiche simplement tous les pôles.
    @pole_keys            = present_pole_keys
    @selected_poles       = requested_poles(@pole_keys)
    # ISC-1476 — la couleur et le libellé de chaque pastille, posés ICI, comme
    # la couleur de chaque projet de la liste-filtre : aucune vue ne les
    # recalcule.
    @pole_colors          = @pole_keys.to_h { |k| [ k, helpers.pole_color_of(pole_of_key(k)) ] }
    @pole_labels          = @pole_keys.to_h { |k| [ k, pole_of_key(k)&.label || t("ui.cal_hub_transversal") ] }
    @project_colors       = @projects.to_h { |p| [ p.id, project_color(p) ] }
    # La modale « Calendriers à afficher » range les projets sous leur pôle,
    # avec la même clé que les pastilles (et donc le même ordre).
    @project_pole_keys    = @projects.to_h { |p| [ p.id, pole_key(p) ] }
    @selected_project_ids = selected_project_ids
    # ISC-1080 (#1171) — LA COUCHE TÂCHES NE S'ÉLARGIT PAS. Un événement est un
    # fait public du collectif (« il se passe quelque chose ce jour-là ») ; une
    # tâche est un engagement interne à un projet. Les remonter toutes noierait
    # l'écran et déborderait la demande, qui ne parle que d'événements. D'où deux
    # jeux d'identifiants : les événements lisent tout le hub, les tâches restent
    # sur `accessible_to`.
    # ISC-1339 (#1273) — et elle ne s'élargit pas davantage aux ARCHIVÉS. L'écran
    # s'ouvre à l'histoire du collectif ; « ce qui est dû » reste au présent.
    @task_project_ids     = @selected_project_ids & active_member_projects.map(&:id)

    @grid_start = @month.beginning_of_month.beginning_of_week(:monday).to_date
    @grid_end   = @month.end_of_month.end_of_week(:monday).to_date
    # 2026-11-27 (Michael) - ouvert depuis la sidebar (aucun `month` dans l'URL),
    # le mois en cours ne montre plus ses semaines DÉJÀ PASSÉES : la grille
    # commence à la semaine courante. Seul l'AFFICHAGE de la grille est rogné ;
    # les données restent celles du mois entier (bandeaux, compteurs, agenda).
    # Un mois choisi (flèches, sélecteur, « Afficher les semaines passées »)
    # porte `month` et s'affiche en entier.
    @visible_grid_start = past_weeks_hidden? ? Date.current.beginning_of_week(:monday) : @grid_start
    @hidden_past_weeks  = (@visible_grid_start - @grid_start).to_i / 7
    # 2026-10-28 (Michael) — les CONGÉS SCOLAIRES du hub (Paramètres du hub)
    # teintent les jours de la grille et s'annoncent en tête de semaine dans
    # l'agenda. Un fait du hub, pas d'un projet : aucun filtre ne les retire.
    @school_holidays = current_hub.training_holidays.where(date: @grid_start..@grid_end).to_a
    @school_holiday_by_day = @school_holidays.index_by(&:date)
    @school_holiday_ranges = TrainingHoliday.ranges(@school_holidays)
    # 2026-10-28 (Michael) — les ANNIVERSAIRES des membres actifs du hub (les
    # humains qui y ont un accès), saisis dans « Mon compte ». Comme les congés :
    # un fait du hub, aucun filtre de projet ou de pôle ne les retire.
    @birthdays_by_day = User.birthdays_by_day(current_hub.users.where(kind: "human"), @grid_start..@grid_end)

    @items_by_day = Hash.new { |h, k| h[k] = [] }
    # ISC-161/162 — même règle que le calendrier de projet : un multi-jours est un
    # bandeau de semaine, pas une pastille par case. La couleur du projet suit le
    # bandeau, c'est elle qui dit d'où vient l'événement sur un écran cross-projet.
    events = show_events? ? event_recordings(@selected_project_ids, @grid_start..@grid_end).to_a : []
    tasks = show_tasks? ? todo_recordings(@task_project_ids, @grid_start..@grid_end).to_a : []
    # ISC-1078 (#1171) — « ce qui me concerne » est calculé UNE FOIS, ici, en deux
    # requêtes bornées, et les trois lecteurs (puces, bandeaux, agenda) lisent le
    # même booléen porté par l'item. Un `entry.participants.include?(...)` recopié
    # dans chaque partial serait une règle à tenir d'accord à trois endroits — et
    # un N+1 sur l'écran qui agrège tout le hub.
    @mine_recording_ids = mine_recording_ids(events)
    @bands, @band_lanes = build_bands(events, @grid_start, @grid_end,
                                      mine: @mine_recording_ids, archives: archived_project_ids)
    @bands.each_value { |list| list.each { |b| b[:color] = project_color(b[:recording].bucket) } }
    # #1379 (ISC-1463/1465) — UNE FICHE PAR ÉVÉNEMENT, posée une fois. La puce,
    # le bandeau, la ligne d'agenda, l'entrée « À venir » et la BULLE lisent la
    # même fiche : qui organise, qui participe, le pôle, « Tu y participes ».
    @cards = {}
    # La destination du bandeau d'une séance vient de la fiche, comme celle de
    # la puce : une session Academy fermée n'y mène pas (vitrine, 2026-10-05).
    @bands.each_value { |list| list.each { |b| b[:href] = event_card(b[:recording])[:href] if b[:kind] == :event } }
    build_event_items(events)
    build_todo_items(tasks)
    @items_by_day.each_value { |items| items.sort_by! { |i| [ i[:all_day] ? 0 : 1, i[:sort_at] ] } }
    @pole_counts = pole_counts
    @upcoming    = build_upcoming
    # 2026-11-04 (Michael) — « ça doit être plus clair que la vue est filtrée ».
    @active_filters = active_filters
    @hidden_count   = hidden_event_count if @active_filters.any?
  end

  # Composer « Nouvel événement » du calendrier général (art. 1120, G1). Comme le
  # calendrier est cross-projet, le composer riche partagé (`schedule_entries/_form`)
  # est monté avec un sélecteur de projet/hub cible. `date` (YYYY-MM-DD) posé au clic
  # sur une case → composer prérempli à ce jour (9 h). Rendu en modale (Turbo Frame)
  # ou en page pleine (repli accessible, sans JS). ISC-54.
  def new_event
    # ISC-1077 (#1171) — le composer ne propose QUE les projets où l'on a le droit
    # d'écrire. Ouvrir le calendrier du hub en lecture n'ouvre pas la création :
    # l'écran s'élargit, la frontière d'écriture ne bouge pas d'un iota.
    #
    # ISC-1340 (#1273) — et un projet ARCHIVÉ n'y entre pas non plus : l'écran
    # s'élargit à l'histoire, on n'écrit pas dans un chantier rangé.
    @projects = active_member_projects
    if @projects.empty? && !turbo_frame_request?
      redirect_to(calendar_path(ancienne: params[:ancienne].presence), alert: t("flash.calendar.no_project")) and return
    end
    # La page pleine redirige vers le composer React (le jour visé, le hub courant) ; la modale Turbo du
    # calendrier v1 (`?ancienne=1`) reste servie.
    return if !turbo_frame_request? && redirects_hub_screen_to_react(hub: current_hub.id, date: date_iso(params[:date]))
    @entry = ScheduleEntry.new(starts_at: start_for(params[:date]))
    # Participants sélectionnables : les membres de tous les projets accessibles du
    # hub (le projet cible n'étant pas encore choisi). `assign_participants` ne fait
    # que résoudre les IDs → aucun risque de fuite inter-hub.
    @members = active_member_projects.flat_map(&:members).uniq
  end

  # Création depuis le calendrier général — résout le projet/hub cible puis délègue
  # au composer riche partagé (concern `ScheduleEntryComposition`), exactement comme
  # le composer d'un projet. Tolère l'ancien scope `event`/`project_id` (compat rétro
  # ISC-54/58/59). ISC-54.
  def create_event
    project = resolve_target_project
    redirect_to(new_calendar_event_path(ancienne: params[:ancienne].presence), alert: t("flash.calendar.no_project")) and return unless project

    schedule = ensure_schedule(project)
    recording = create_schedule_entry!(schedule)
    # `ancienne` (posé par le composer de la page v1 qu'on lit) garde la page v1 d'arrivée ; sinon l'Agenda React.
    redirect_to calendar_path(month: recording.recordable.starts_at&.strftime("%Y-%m"), ancienne: params[:ancienne].presence),
                notice: t("flash.schedule_entries.added")
  end

  # Subscribable hub-wide iCal feed — token-authed (no session), honoring the
  # active filters passed as query params. ISC-55.
  def ical
    user = User.find_signed!(params[:token], purpose: :calendar_feed)
    hub  = user.hubs.find_by(id: params[:hub_id])
    return head(:not_found) unless hub

    Current.user = user
    Current.hub  = hub
    @scope = SCOPES.include?(params[:scope]) ? params[:scope] : "everyone"
    @show  = SHOWS.include?(params[:show]) ? params[:show] : "events"
    @query = params[:q].to_s.strip
    # #821 — « Le flux iCal honore les mêmes paramètres ». Un abonnement qui
    # ignorerait la personne ou le type déverserait dans l'agenda du lecteur
    # exactement ce que l'écran venait de retirer.
    @person_id = filtered_person_id
    @scope = "everyone" if @person_id
    @filter_user_id = @person_id || (user.id if @scope == "mine")

    # ISC-1080 (#1171) — LE FLUX iCAL NE S'ÉLARGIT PAS À TOUT LE HUB. Le calendrier
    # s'est ouvert à tout le collectif (ISC-1077) ; un abonnement d'agenda, lui,
    # n'est pas un écran qu'on parcourt : il déverse dans le téléphone du lecteur,
    # pour toujours, tout ce qu'on y met. Il reste donc sur `accessible_to` des deux
    # côtés — les projets ET la base de recordings (`visible_recordings`).
    #
    # ISC-1341 (#1273) — MAIS IL SUIT L'ÉCRAN SUR LES ARCHIVES, et sur elles seules.
    # « Et le flux iCal suit » (Michael, 2026-09-17) : un abonné qui a rangé son
    # chantier ne doit pas voir son historique s'évaporer de son agenda. D'où deux
    # jeux d'identifiants là où il n'y en avait qu'un — les ÉVÉNEMENTS lisent la
    # liste élargie, les TÂCHES restent sur la liste active (ISC-1339).
    event_ids = feed_event_projects.map(&:id)
    task_ids  = active_member_projects.map(&:id)
    if params[:project_ids].present?
      requests = Array(params[:project_ids]).map(&:to_i)
      event_ids &= requests
      task_ids  &= requests
    end
    # #1379 (ISC-1462) — « Le flux iCal honore le filtre de pôle comme les
    # autres filtres. » Un abonnement copié depuis un écran filtré sur
    # « Academy » ne déverse que l'Academy.
    #
    # #1382 (ISC-1477) — c'est `poles[]` (le vrai pôle), plus `kinds[]`. Les
    # clés valides sont les pôles ACTIVÉS du hub et `none` : une clé inconnue
    # (ou celle d'un autre hub) ne filtre rien.
    valid = hub.poles.where(enabled: true).pluck(:id).map(&:to_s) + [ CROSS_CUTTING ]
    poles = Array(params[:poles]).map(&:to_s) & valid
    task_ids &= active_member_projects.select { |p| poles.include?(pole_key(p)) }.map(&:id) if poles.any?
    range = (Date.current.beginning_of_month - 1.month)..(Date.current + 1.year)

    recordings = show_events? ? event_recordings(event_ids, range, base: visible_recordings, flow: true).to_a : []
    # Calendrier unique (2026-12-15) : le pôle d'un événement est le sien (sinon
    # celui de son projet), le filtre se lit donc événement par événement.
    recordings.select! { |r| poles.include?(event_pole_key(r)) } if poles.any?
    recordings += todo_recordings(task_ids, range).to_a if show_tasks?
    render plain: IcalFeed.new(name: "#{hub.name} · #{I18n.t("app.name")}", recordings: recordings).to_s, content_type: "text/calendar"
  rescue ActiveSupport::MessageVerifier::InvalidSignature, ActiveRecord::RecordNotFound
    head :not_found
  end

  private

  # `/calendar` redirige vers l'Agenda React, qui porte les mêmes filtres. Chaque paramètre est BORNÉ comme le lit
  # la page v1 (jamais la valeur brute de la requête) : le mois, « ce qui me concerne », la personne du hub, les
  # projets que la personne lit (un id d'un autre hub tombe), les pôles du hub (leur clé React), la recherche
  # (100 signes), « Événements / Tâches » ; les clés de la requête qu'on n'emporte pas sont retirées (nil).
  # `?ancienne=1` garde la page v1 (`redirects_hub_screen_to_react`).
  def redirects_calendar_to_react
    return false if params[:ancienne].present?

    @projects = readable_projects
    ids = Array(params[:project_ids]).map { |i| i.to_s =~ /\A\d+\z/ ? i.to_i : nil }.compact & @projects.map(&:id)
    # Un filtre de projets qui ne retient rien (ids étrangers) reste un filtre : jamais « tous ».
    ids = [ 0 ] if params[:project_ids].present? && ids.empty?
    month = params[:month].present? ? parse_month(params[:month]) : nil
    redirects_hub_screen_to_react(
      # La semaine est le défaut de l'Agenda React (#381) : le mois ne s'écrit que si la page v1 le demandait, par sa
      # grille choisie (`view=calendar`) ou par un mois visé sans vue choisie (un lien `calendar_path(month:)`).
      vue: (params[:view] == "calendar" || (params[:view].blank? && month) ? "mois" : nil),
      date: month&.iso8601,
      scope: (params[:scope] == "mine" ? "moi" : nil),
      personne: filtered_person_id,
      q: (params[:q].is_a?(String) ? params[:q].strip.first(100).presence : nil),
      projets: ids.presence&.join(","),
      favoris: (ids.empty? && params[:starred].present? ? "1" : nil),
      poles: poles_react(Array(params[:poles]).map(&:to_s)),
      show: (SHOWS.include?(params[:show].to_s) ? params[:show].to_s : nil)
    )
  end

  # Les pôles demandés (identifiants du hub, ou `none`) en clés de pastille de l'Agenda React : la clé canonique du
  # pôle ACTIVÉ du hub courant, `pole-<id>` pour un pôle propre au hub, `cross_cutting` pour « sans pôle ».
  def poles_react(requests)
    keys = current_hub.poles.where(enabled: true, id: requests.grep(/\A\d+\z/)).order(:id).map { |po| po.canonical_key.presence || "pole-#{po.id}" }
    keys << "transversal" if requests.include?(CROSS_CUTTING)
    keys.uniq.join(",").presence
  end

  def date_iso(value)
    Date.iso8601(value.to_s).iso8601
  rescue ArgumentError, TypeError, Date::Error
    nil
  end

  # La personne demandée, bornée aux membres du hub — proposer (ou honorer) un
  # `person_id` d'ailleurs serait un filtre qui ment, et sur un écran cross-projet
  # ce serait aussi une porte. Ce n'est pas la garde d'accès : `visible_recordings`
  # borne déjà au hub et à l'accès projet.
  def filtered_person_id
    id = params[:person_id]
    return unless id.is_a?(String) && id.present? # un tableau ou un hash forgé ne filtre rien

    id.to_i if current_hub.users.exists?(id: id)
  end

  def show_events? = @show != "tasks"
  def show_tasks?  = @show != "events"

  # Le mois en cours, ouvert sans `month` : ses semaines passées se masquent.
  def past_weeks_hidden?
    params[:month].blank? && @month == Date.current.beginning_of_month
  end

  # Sans `month`, le mois courant. `Date.parse("-01")` remplissait le mois
  # depuis l'horloge système (hors `travel_to`) : deux tests rougissaient
  # dès décembre 2026.
  def parse_month(str)
    return Date.current.beginning_of_month if str.blank?

    Date.parse("#{str}-01")
  rescue ArgumentError, TypeError
    Date.current.beginning_of_month
  end

  # ISC-1077 (#1171) — LA PORTE DU CALENDRIER DU HUB, et elle est ICI seule.
  #
  # Michael, 2026-09-09, après la réunion Academy : « sur Notion, tout le monde
  # voyait tous les événements de tout ce qui se passait chez Semisto […] et quand
  # on va dans le calendrier de Terranova, on ne voit que les événements qui sont
  # liés au projet dans lequel on se trouve ». Un stagiaire membre d'un seul
  # projet ouvrait un calendrier quasi vide — alors que ce qu'on vient y chercher,
  # c'est justement la dynamique du collectif.
  #
  # La porte passe donc d'`accessible_to`-plus-`all_access` à
  # `Project.readable_in_hub` (#1170) : tout ce qui est VIVANT dans le hub. Ce qui
  # NE s'ouvre pas pour autant : la corbeille et les gabarits (exclus par
  # `readable_in_hub` lui-même), les projets ARCHIVÉS (`.active`), et ceux dont
  # l'outil Calendrier est ÉTEINT (`with_calendar`, bascule #616 — éteindre le
  # calendrier d'un projet continue de le retirer de l'écran cross-projet).
  # L'isolation inter-hubs reste absolue : `readable_in_hub` est PAR HUB et rend
  # `none` sans hub.
  #
  # Tout en découle : la liste-filtre et l'intersection des `project_ids` de l'URL
  # (un id forcé ne ressuscite rien). Ce qui n'en découle PAS, et c'est le point
  # dur : le composer et la couche tâches — tous deux sur `active_member_projects`.
  #
  # ÉCART ASSUMÉ vis-à-vis de la lettre de l'issue #1171, qui nommait
  # `accessible_projects` comme la porte : ce nom est celui d'`ApplicationController`,
  # où il vaut `Project.accessible_to`. Lui faire dire l'inverse dans ce contrôleur
  # seul aurait été un piège pour le prochain lecteur. La porte est toujours À UN
  # SEUL ENDROIT ; elle porte simplement son vrai nom.
  #
  # ── ISC-1335→1337 (#1273) — LES PROJETS ARCHIVÉS RENTRENT ───────────────────
  #
  # Michael, 2026-09-17 : « le calendrier est l'historique, pas la liste des
  # chantiers en cours ». Le `.active` d'hier posait un choix qu'on ne devrait pas
  # avoir à faire — ranger le chantier fini, OU garder son histoire. Pire : le
  # projet quittait AUSSI la liste-filtre, si bien que rien à l'écran ne disait
  # qu'il manquait quelque chose.
  #
  # L'élargissement est INCONDITIONNEL : aucune bascule, aucun paramètre, aucune
  # préférence mémorisée (écartés explicitement). Le précédent est celui de
  # `readable_in_hub`, qui tolère déjà `archived` : archiver RANGE, ça ne JETTE pas.
  #
  # Ce qui reste fermé le reste, et `readable_in_hub` le tient tout seul : la
  # CORBEILLE et les GABARITS. Ce qui reste fermé ici : les projets dont l'outil
  # Calendrier est ÉTEINT (`with_calendar`, bascule #616 — actif ou archivé, un
  # calendrier éteint reste hors de l'écran). L'isolation inter-hubs reste absolue :
  # `readable_in_hub` est PAR HUB et rend `none` sans hub.
  def readable_projects
    @readable_projects ||=
      Project.readable_in_hub(Current.user, current_hub)
             .or(Project.academy_showcase_in_hub(current_hub)) # la vitrine Academy (2026-10-05)
             .with_calendar.includes(:pole).order(:name).to_a
  end

  # ISC-1337 (#1273) — l'ensemble des projets RANGÉS de l'écran, calculé UNE FOIS
  # ici pour être posé sur chaque item par le constructeur. C'est exactement la
  # mécanique de `cancelled:` (ISC-1040) et de `mine:` (ISC-1078) : les trois
  # lecteurs (puce, bandeau, agenda) lisent un booléen porté par l'item, et jamais
  # un `project.archived?` recalculé en vue — une règle recopiée à trois endroits
  # est une règle libre de diverger, et ici ce serait en plus un N+1 sur l'écran
  # qui agrège tout le hub.
  def archived_project_ids
    @archived_project_ids ||= Array(@projects).select(&:archived?).map(&:id).to_set
  end

  # ISC-1077/1080 (#1171) — LE PÉRIMÈTRE ÉTROIT, celui d'avant : les projets dont
  # on est membre, les `all_access`, et tous si l'on est admin du hub.
  #
  # ISC-1341 (#1273) — IL SERVAIT TROIS MAÎTRES, IL N'EN SERT PLUS QUE DEUX.
  # `member_projects` gouvernait à la fois ce qui ÉCRIT (le composer), ce qui
  # PORTE LES TÂCHES et ce qui SORT en iCal. L'élargissement du flux aux projets
  # archivés (et de lui seul) oblige à séparer : une liste qui décrit un DROIT
  # D'ÉCRIRE ne peut pas, en même temps, décrire ce qu'un abonnement déverse.
  #
  # CELLE-CI est la liste ACTIVE : appartenance + `active`. Elle gouverne
  #   · le composer « Nouvel événement » (`new_event`, `resolve_target_project`) —
  #     on n'écrit PAS dans un projet rangé, et cette frontière ne bouge pas d'un
  #     iota (ISC-1340) ;
  #   · la couche TÂCHES, à l'écran comme au flux (ISC-1339) — une tâche est un
  #     engagement interne EN COURS ; celles d'un chantier rangé n'ont rien à
  #     faire dans un « ce qui est dû ».
  # Les projets où l'on a un rôle (`accessible_to`, archivés compris) — la
  # coordination d'une session Academy, au sens de la bulle.
  def coordination_project_ids
    @coordination_project_ids ||= Project.accessible_to(Current.user, current_hub).pluck(:id).to_set
  end

  def active_member_projects
    @active_member_projects ||=
      Project.calendar_targets_for(Current.user, current_hub).includes(:pole).order(:name).to_a
  end

  # ISC-1341 (#1273) — LA LISTE QUI SORT, et elle ne vaut QUE pour les ÉVÉNEMENTS
  # du flux iCal. Même appartenance que ci-dessus (`accessible_to` : un abonnement
  # ne déverse jamais dans le téléphone du lecteur un projet qu'il ne pouvait pas
  # déjà lire — l'ouverture en lecture d'ISC-1077 ne l'a pas emporté), mais SANS
  # `.active` : le flux suit l'écran, décision Michael du 2026-09-17.
  #
  # La base de recordings, elle, ne bouge pas (`visible_recordings` à l'appel de
  # `event_recordings`) : seule la LISTE DE PROJETS s'élargit.
  def feed_event_projects
    @feed_event_projects ||=
      Project.accessible_to(Current.user, current_hub)
             .where(is_template: false).with_calendar.includes(:pole).order(:name).to_a
  end

  def starred_project_ids
    ProjectMembership.where(user: Current.user, project_id: @projects.map(&:id), starred: true).pluck(:project_id)
  end

  # `poles:` — #1379/#1382 (ISC-1477). Par défaut les pôles allumés ;
  # `poles: []` rend l'ensemble SANS le filtre de pôle, celui dont on compte les
  # pastilles (une pastille éteinte garde son compteur : c'est ce qu'on
  # rallumerait).
  def selected_project_ids(poles: @selected_poles)
    ids = @projects.map(&:id)
    ids &= Array(params[:project_ids]).map(&:to_i) if params[:project_ids].present?
    ids &= @starred_ids if @only_starred
    ids &= @projects.select { |p| poles.include?(pole_key(p)) }.map(&:id) if poles.any?
    ids
  end

  # #1382 (ISC-1477) — LA CLÉ DE FILTRE d'un projet : l'identifiant de son pôle
  # s'il est ACTIVÉ, sinon « Transversal ». Un pôle désactivé n'a pas de
  # pastille ; ranger ses projets sous « Transversal » plutôt que nulle part
  # garde vraie la règle de la rangée — chaque événement est sous UNE
  # pastille, et l'éteindre le retire. (Sa couleur et l'en-tête de bulle
  # restent ceux de son pôle, comme sur la page du projet : c'est la donnée du
  # projet, pas le filtre.)
  #
  # Zéro requête : le pôle est préchargé sur toutes les listes de projets.
  def event_pole_key(recording)
    pole = recording.recordable.pole || recording.bucket.pole
    pole&.enabled? && pole.hub_id == current_hub.id ? pole.id.to_s : CROSS_CUTTING
  end

  def pole_key(project)
    pole = project.pole
    pole&.enabled? && pole.hub_id == current_hub.id ? pole.id.to_s : CROSS_CUTTING
  end

  # Le `Pole` d'une clé de pastille (nil pour « Transversal »), lu parmi les
  # pôles déjà préchargés sur les projets de l'écran — aucune requête.
  def pole_of_key(key)
    @poles_by_key ||= @projects.filter_map(&:pole).uniq.index_by { |po| po.id.to_s }
    @poles_by_key[key]
  end

  # #1382 (ISC-1477) — les pôles PRÉSENTS parmi les projets lisibles : une
  # pastille par pôle ACTIVÉ auquel au moins un projet est rattaché, dans
  # l'ordre de `position`, puis « Transversal » s'il y a des projets sans pôle.
  # Une pastille pour un pôle sans projet serait un filtre qui ne filtre rien.
  def present_pole_keys
    keys = @projects.map { |p| pole_key(p) }.uniq
    poles = (keys - [ CROSS_CUTTING ]).map { |k| pole_of_key(k) }.sort_by { |po| [ po.position, po.id ] }
    poles.map { |po| po.id.to_s } + (keys.include?(CROSS_CUTTING) ? [ CROSS_CUTTING ] : [])
  end

  # Les pôles allumés d'après l'URL, bornés aux pôles présents. Tous allumés
  # s'écrit `[]` : « aucune pastille éteinte = tous les pôles ».
  def requested_poles(present)
    requests = Array(params[:poles]).map(&:to_s) & present
    requests.sort == present.sort ? [] : requests
  end

  # #1379 (ISC-1462) — le compteur de chaque pastille : les événements du MOIS
  # affiché, sous tous les filtres de l'écran SAUF celui des pôles. Une seule
  # requête (un `pluck`), pas une par pôle.
  def pole_counts
    return {} unless show_events?

    month = @month.beginning_of_month..@month.end_of_month
    key_of = @projects.to_h { |p| [ p.id, pole_key(p) ] }
    event_recordings(selected_project_ids(poles: []), month)
      .pluck("recordings.bucket_id").map { |id| key_of[id] }.tally
  end

  # #1379 (ISC-1466) — LA COLONNE « À VENIR ». Elle part d'AUJOURD'HUI, pas du
  # mois affiché — le 22 septembre elle montre déjà octobre — et obéit aux
  # MÊMES filtres que l'écran (`@selected_project_ids`, personne, recherche,
  # « ce qui me concerne » : tout passe par `event_recordings`).
  #
  # Deux requêtes BORNÉES, jamais « tout le hub » : les deux semaines qui
  # viennent (plafonnées), puis les quatre suivants. Un événement annulé n'y
  # entre pas : on n'annonce pas ce qui n'aura pas lieu.
  def build_upcoming
    groups = { this_week: [], next_week: [], later: [] }
    return groups unless show_events?

    today     = Date.current
    week_end   = today.end_of_week(:monday)
    proch_end = week_end + 7
    near = event_recordings(@selected_project_ids, today..proch_end)
                .where("se.cancelled_at IS NULL")
                .reorder("se.starts_at ASC", "recordings.id ASC").limit(UPCOMING_NEAR_LIMIT).to_a
    later = event_recordings(@selected_project_ids, (proch_end + 1)..(today + 1.year))
                  .where("se.cancelled_at IS NULL").where("se.starts_at > ?", proch_end.end_of_day)
                  .reorder("se.starts_at ASC", "recordings.id ASC").limit(UPCOMING_LATER_LIMIT).to_a

    near.each do |r|
      day = [ r.recordable.starts_at.to_date, today ].max
      groups[day <= week_end ? :this_week : :next_week] << event_card(r).merge(day: day)
    end
    later.each { |r| groups[:later] << event_card(r).merge(day: r.recordable.starts_at.to_date) }
    groups
  end

  # #1379 (ISC-1463/1464/1465) — LA FICHE d'un événement, calculée UNE fois par
  # recording et lue telle quelle par tous les lecteurs de l'écran. Tout y vient
  # des préchargements d'`event_recordings` : aucune requête par événement.
  #
  # `people` — TOUS les visages, dédoublonnés, ORGANISATEURS D'ABORD : une paire
  # `[user, organise?]` par personne. La vue rend l'anneau sur `organise?`, elle
  # ne reconstitue jamais l'ordre ni le dédoublonnage.
  def event_card(recording)
    @cards[recording.id] ||= begin
      e = recording.recordable
      organizations = e.organizers.to_a
      parts = e.participants.to_a
      organization_ids = organizations.map(&:id).to_set
      me = Current.user&.id
      # … et la bulle n'ouvre la COORDINATION (inscriptions, présences, to-dos)
      # qu'à qui en fait partie : depuis « Fermer Academy » (2026-10-05), une
      # session n'est plus lisible par le reste du hub, sa séance n'est qu'une
      # vitrine. Lue pour TOUTE fiche, academy ou non : une requête par écran,
      # fixe, quel que soit le mélange de projets du mois (cf. ISC-1463).
      workable = coordination_project_ids.include?(recording.bucket_id) || !recording.bucket.academy?
      # Retour terrain du 2026-10-05 — une séance Academy renvoie tout le hub
      # vers la page publique de son ACTIVITÉ (le type), pas vers la
      # coordination. `training_type` est préchargé par `event_recordings`.
      site = (UrlWeb.sure(recording.bucket.training_type&.website_url) if recording.bucket.academy?) # un lien seulement vers une adresse http(s)
      {
        recording: recording, entry: e, project: recording.bucket,
        # #1382 (ISC-1478) — l'en-tête de bulle dit le VRAI pôle : « Academy ·
        # Academy », ou « Transversal · Semisto HQ » pour un projet sans pôle.
        pole_label: helpers.pole_label(recording.bucket) || t("ui.cal_hub_transversal"),
        color: project_color(recording.bucket),
        organizers: organizations, participants: parts,
        people: organizations.map { |u| [ u, true ] } + parts.reject { |u| organization_ids.include?(u.id) }.map { |u| [ u, false ] },
        # ISC-1464 — « à moi » = je suis dans les PARTICIPANTS. Organiser ne
        # suffit pas (décision Michael, 2026-09-22) ; le filtre, lui, reste large.
        mine: parts.any? { |u| u.id == me },
        organizes: organization_ids.include?(me),
        cancelled: e.cancelled?,
        archived: archived_project_ids.include?(recording.bucket_id),
        time_label: (e.all_day ? nil : e.starts_at.strftime("%H:%M")),
        website_url: site,
        openable: workable,
        # La destination des puces (grille, agenda, « À venir ») quand la bulle
        # ne s'ouvre pas : la fiche si on peut l'ouvrir, sinon la page du site,
        # sinon rien — jamais un lien qui rendrait 404.
        href: (workable ? schedule_entry_path(recording) : site)
      }
    end
  end

  # Le mode retenu : ce que l'URL demande (et on l'enregistre alors), sinon ce que
  # l'utilisateur avait choisi, sinon les événements seuls.
  def remembered_show(key)
    if SHOWS.include?(params[:show])
      Current.user.remember_view_preference!(key, params[:show])
      params[:show]
    else
      Current.user.view_preference(key).presence_in(SHOWS) || "events"
    end
  end

  # 2026-11-04 (Michael) — LES FILTRES EN COURS, en clair : ce que le bandeau
  # « Vue filtrée » énumère au-dessus du calendrier. Un libellé par filtre qui
  # RETIRE des événements ; le mode Événements/Tâches n'en est pas un (c'est ce
  # qu'on montre, pas ce qu'on cache).
  def active_filters
    filters = []
    filters << t("ui.cal_filtered_mine") if @scope == "mine"
    if @person_id
      person = @people.find { |u| u.id == @person_id }
      filters << t("ui.cal_filtered_person", name: person&.display_name.to_s)
    end
    if @selected_poles.any?
      filters << t("ui.cal_filtered_poles", poles: @selected_poles.map { |k| @pole_labels[k] }.to_sentence)
    end
    filters << t("ui.cal_filtered_starred") if @only_starred
    if params[:project_ids].present?
      filters << t("ui.cal_filtered_projects", count: @selected_project_ids.size, total: @projects.size)
    end
    filters << t("ui.cal_filtered_query", query: @query) if @query.present?
    filters
  end

  # Combien d'événements du MOIS AFFICHÉ les filtres retirent : ceux de tout le
  # collectif, moins ceux qu'on voit. Deux `count`, seulement quand la vue est
  # filtrée. Même périmètre que les pastilles de pôle (le mois, pas la grille).
  def hidden_event_count
    return 0 unless show_events?

    month = @month.beginning_of_month..@month.end_of_month
    seen = event_recordings(@selected_project_ids, month).count
    all = without_person_and_query { event_recordings(@projects.map(&:id), month).count }
    [ all - seen, 0 ].max
  end

  # `event_recordings` lit la personne et la recherche sur l'instance : on les
  # lève le temps d'un bloc, et on les repose quoi qu'il arrive.
  def without_person_and_query
    person, query = @filter_user_id, @query
    @filter_user_id = nil
    @query = nil
    yield
  ensure
    @filter_user_id = person
    @query = query
  end

  # ISC-1078 (#1171) — LES RECORDINGS QUI SONT « À MOI », la TEINTE de l'écran.
  #
  # #1379 (ISC-1464) — « À MOI » = JE SUIS DANS LES PARTICIPANTS, et rien d'autre.
  # Décision Michael du 2026-09-22 : organiser sans participer ne teinte pas.
  # Jusque-là la teinte suivait la définition du FILTRE (participant OU
  # organisateur) ; les deux se séparent volontairement :
  #   · la TEINTE dit « j'y serai » — ma présence ;
  #   · le filtre « Ce qui me concerne » (`scope=mine`, `@filter_user_id` dans
  #     `event_recordings`) garde la définition large d'ISC-1079 : ce que
  #     j'organise me concerne, même si je n'y vais pas. NE PAS ALIGNER les deux.
  #
  # Zéro requête : les participants sont préchargés par `event_recordings`.
  # La clé est l'identifiant du RECORDING, pas celui du recordable : sur un écran
  # qui mêle `ScheduleEntry` et `Todo`, deux recordables de types différents
  # partagent allègrement le même id.
  def mine_recording_ids(recordings)
    return Set.new if Current.user.nil?

    recordings.select { |r| r.recordable_type == "ScheduleEntry" && r.recordable.participants.any? { |u| u.id == Current.user.id } }
              .map(&:id).to_set
  end

  # `base` — la relation de départ, et c'est une décision PAR APPELANT :
  #   · l'ÉCRAN lit `openable_recordings` (#1170) — tout projet vivant du hub,
  #     membre ou pas. C'est ISC-1077. Depuis le 2026-10-05, plus la vitrine
  #     Academy (`Recording.on_hub_calendar_for`) : les séances des sessions
  #     fermées passent dans la grille, sans porte vers le projet.
  #   · le FLUX iCAL lit `visible_recordings` — il n'a pas bougé (ISC-1080).
  # Le paramètre existe pour que l'intention se LISE à l'appel, plutôt que de se
  # déduire du jeu d'identifiants qu'on passe à côté.
  #
  # `flow` — l'autre décision par appelant : une SÉRIE récurrente se lit de deux
  # façons, jamais des deux à la fois (Michael, 2026-10-26 : « Les midis
  # Terranova » deux fois le lundi 2 novembre dans « Semaine prochaine »).
  #   · l'ÉCRAN rend les OCCURRENCES (🗓️) ; la règle (🔄) n'est qu'un
  #     planificateur, comme sur le calendrier de projet
  #     (`SchedulesController#event_recordings`). La rendre aussi doublait la
  #     première date — grille, agenda, « À venir », compte des pôles.
  #   · le FLUX iCAL émet la RÈGLE avec sa RRULE et jamais ses occurrences, que
  #     l'agenda abonné déroule lui-même (`SchedulesController#event_feed_recordings`).
  #     La règle y reste tant qu'elle existe, même partie avant la fenêtre.
  def event_recordings(ids, range, base: Recording.on_hub_calendar_for(Current.user, current_hub), flow: false)
    pane = "se.starts_at <= :finish AND COALESCE(se.ends_at, se.starts_at) >= :start"
    pane = "se.recurrence_role = 'series' OR (#{pane})" if flow
    rel = base.active
            .not_in_cancelled_activity # #995 — vaut pour l'écran ET pour le flux iCal, qui passe ici
            .where(recordable_type: "ScheduleEntry", bucket_id: ids)
            .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
            .where("se.starts_at IS NOT NULL")
            .where("se.recurrence_role != ?", flow ? "instance" : "series")
            .where(pane, finish: range.last.end_of_day, start: range.first.beginning_of_day)
            # ISC-1078 (#1171) — les ORGANISATEURS sont préchargés parce que la
            # vue Agenda les rend sous chaque ligne (#746). Un `organizers` par
            # événement se payait déjà ; depuis que l'écran agrège TOUT le hub,
            # il se paierait quarante fois au lieu de trois.
            #
            # ISC-1412 (#1331) — et les PARTICIPANTS avec leur pièce jointe
            # d'avatar. La case du hub montre désormais les visages, comme celle
            # du calendrier de projet : c'est le cas d'école du N+1, une grille
            # de quarante événements demandant quarante listes de participants
            # puis autant de `avatar.attached?`. `shared/_avatar` interroge la
            # pièce jointe AVANT de savoir s'il y en a une — sans
            # `avatar_attachment`, un mois chargé payait une requête par visage
            # alors même qu'aucun n'a d'image. Le `:blob` sert la variante.
            #
            # #1379 (ISC-1463) — les ORGANISATEURS ont désormais un visage eux
            # aussi (en tête de la grappe, cerclés) : même préchargement jusqu'à
            # leur pièce jointe d'avatar.
            #
            # #1382 (ISC-1479) — et le PÔLE du projet : la couleur et l'en-tête
            # de bulle le lisent ; sans lui, une requête par événement.
            .preload(bucket: [ :pole, :training_type ], recordable: [ { organizers: { avatar_attachment: :blob } },
                                                  { participants: { avatar_attachment: :blob } } ])
    # #821 — le filtre par personne est celui d'un PARTICIPANT de l'événement.
    # `mine` n'en est que le cas particulier où la personne est celle qui regarde.
    #
    # ISC-1079 (#1171) — et il compte désormais aussi les ORGANISATEURS : les deux
    # listes sont indépendantes depuis #746, et « la semaine de Louis » sans les
    # réunions que Louis organise est une semaine qui ment. Deux `EXISTS` plutôt
    # que deux `JOIN` : deux jointures un-à-plusieurs sur la même ligne la
    # dupliqueraient, et l'écran rendrait l'événement deux fois.
    if @filter_user_id
      rel = rel.where(
        "EXISTS (SELECT 1 FROM schedule_entry_participants sep WHERE sep.schedule_entry_id = se.id AND sep.user_id = :u) " \
        "OR EXISTS (SELECT 1 FROM schedule_entry_organizers seo WHERE seo.schedule_entry_id = se.id AND seo.user_id = :u)",
        u: @filter_user_id
      )
    end
    rel = rel.where("recordings.title ILIKE ?", "%#{@query}%") if @query.present?
    rel
  end

  def todo_recordings(ids, range)
    rel = visible_recordings.active
            .where(recordable_type: "Todo", bucket_id: ids)
            .joins("JOIN todos t ON t.id = recordings.recordable_id")
            .where("t.due_on BETWEEN ? AND ?", range.first, range.last)
            .where("t.completed = ?", false)
            .preload(:recordable, bucket: :pole) # #1382 — la couleur lit le pôle
    # Côté tâches, la même personne se lit dans les ASSIGNÉS : c'est l'équivalent
    # exact du participant d'un événement.
    rel = rel.joins("JOIN todo_assignments ta ON ta.todo_id = t.id")
             .where("ta.user_id = ?", @filter_user_id) if @filter_user_id
    rel = rel.where("recordings.title ILIKE ?", "%#{@query}%") if @query.present?
    rel
  end

  def build_event_items(recordings)
    recordings.each do |r|
      e = r.recordable
      first = [ e.starts_at.to_date, @grid_start ].max
      last  = [ (e.ends_at || e.starts_at).to_date, @grid_end ].min
      span_first, span_last = e.starts_at.to_date, (e.ends_at || e.starts_at).to_date
      card = event_card(r)
      (first..last).each do |day|
        @items_by_day[day] << {
          recording: r, entry: e, project: r.bucket, kind: :event, all_day: e.all_day,
          color: card[:color], sort_at: e.starts_at, href: card[:href],
          # #1379 (ISC-1463) — les visages : organisateurs d'abord, dédoublonnés.
          people: card[:people], organizers: card[:organizers], organizes: card[:organizes],
          spans: span_last > span_first, starts_here: day == span_first, ends_here: day == span_last,
          time_label: (e.all_day ? nil : e.starts_at.strftime("%H:%M")),
          # ISC-1412 (#1331) — QUI VIENT, lisible depuis la grille du hub.
          # Michael, 2026-09-19 : « les avatars des participants, que le
          # calendrier de projet montre déjà et que la case du hub cache ».
          # Posé ICI comme tout le reste : la vue lit l'item, elle n'interroge
          # jamais `e.participants` elle-même. Préchargé par `event_recordings`
          # — sans quoi ce `.to_a` serait une requête par événement.
          participants: e.participants.to_a,
          cancelled: e.cancelled?, # ISC-1040 (#1161) — posé par le constructeur, jamais relu en vue
          # ISC-1337 (#1273) — « ce chantier est rangé », posé ICI, à côté de
          # `cancelled:` et pour la même raison : les trois lecteurs rendent le
          # même drapeau, aucun ne recalcule `project.archived?`. Les deux
          # marqueurs sont INDÉPENDANTS (ISC-1344) — un événement annulé dans un
          # projet archivé porte les deux pastilles, sans que l'une efface l'autre.
          archived: archived_project_ids.include?(r.bucket_id),
          # ISC-1078 (#1171) — « ça me concerne », posé ICI et lu tel quel par la
          # puce, le bandeau et l'agenda. La couleur du projet dit D'OÙ VIENT
          # l'événement, ce drapeau dit S'IL ME CONCERNE : deux informations, deux
          # canaux, jamais mélangés.
          mine: @mine_recording_ids.include?(r.id)
        }
      end
    end
  end

  def build_todo_items(recordings)
    recordings.each do |r|
      t = r.recordable
      # Une tâche tombe UN jour, son échéance (2026-10-27 : la plage de dates
      # est retirée) — une pastille de case, jamais un bandeau.
      @items_by_day[t.due_on] << {
        recording: r, project: r.bucket, kind: :todo, all_day: true,
        color: project_color(r.bucket), sort_at: t.due_on.to_time,
        spans: false, starts_here: true, ends_here: true,
        time_label: nil
      }
    end
  end

  # #1379 (ISC-1461) — SUR CET ÉCRAN, LA COULEUR EST CELLE DU PÔLE. Elle venait
  # de `project.color`, et presque tout sortait en prune : on ne distinguait pas
  # une formation d'un chantier de design (relevé du 2026-09-22 : 14 événements
  # de septembre, une seule couleur).
  #
  # #1382 (ISC-1476) — LE PÔLE, PAS LE TYPE. #1379 la lisait sur `Project#kind`,
  # qui dit quel GENRE de projet c'est (il pilote Academio et Conceptio), pas de
  # quel pôle il vient : la Weekly Academy, projet « Standard » du pôle
  # Academy, sortait en prune. On lit désormais `project.pole`, avec la palette
  # déjà partagée par « Mes tâches » et le fil (`DashboardHelper#pole_color`) ;
  # sans pôle, la prune par défaut de ce helper. Aucun `kind` n'est touché.
  #
  # Posée ICI, une fois : puce, bandeau, ligne d'agenda, pastille du mini-mois,
  # entrée « À venir », bulle et liste des projets la lisent telle quelle —
  # aucune vue ne recalcule le pôle. Le calendrier de PROJET
  # (`SchedulesController`) ne passe pas par ici.
  def project_color(project)
    helpers.pole_color(project)
  end

  # Target project for a new event. The rich composer posts `target_project_id`;
  # the legacy composer posted `project_id` (both still accepted). "hub" maps to the
  # hub's HQ project — our equivalent of Basecamp's account/company calendar (ISC-59).
  def resolve_target_project
    id = params[:target_project_id].presence || params[:project_id]
    return current_hub.ensure_hq!(Current.user) if id == "hub"
    # ISC-1077 (#1171) — `active_member_projects`, jamais `readable_projects` : la
    # cible d'une CRÉATION est un projet où l'on écrit, et ACTIF (ISC-1340, #1273).
    # `ProjectWriteGuarded` est le filet, pas la porte — une porte qui laisse passer
    # et compte sur le filet rend un 500 là où l'écran doit rendre un refus propre.
    active_member_projects.find { |p| p.id == id.to_i }
  end

  def ensure_schedule(project) = project.schedule_root!(creator: Current.user)
end
