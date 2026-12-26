# v2 : l'Agenda de la couche perso, tous hubs fusionnés (comme « Mes tâches »).
#
# Aucune règle de lecture n'est réécrite ici. Hub par hub, on reprend ce que lit
# l'agenda v1 (`CalendarController#index`) :
#   · la base `Recording.on_hub_calendar_for` (tout projet vivant du hub, plus la
#     vitrine Academy : les séances des sessions fermées passent sans porte) ;
#   · les projets `readable_in_hub` ∪ `academy_vitrine_in_hub` qui ont un
#     calendrier ;
#   · `active`, `not_in_cancelled_activity`, les OCCURRENCES d'une série et
#     jamais sa règle, la fenêtre « commence avant la fin, finit après le début » ;
#   · « Mon agenda » = je participe OU j'organise (ISC-1079) ;
#   · la porte : la fiche si on peut l'ouvrir, sinon la page de l'activité sur
#     le site, sinon rien (une séance de vitrine ne mène jamais à un 404).
# Les congés scolaires et les anniversaires sont des faits du hub : aucun
# filtre ne les retire. La couleur est celle du pôle (ISC-1461/1476).
#
# Les filtres du calendrier v1 y sont aussi, mêmes règles :
#   · `show` : événements, tâches datées, ou les deux (ISC-163, #821). Une tâche
#     est un engagement INTERNE d'un projet actif où l'on est membre : la couche
#     ne s'élargit pas au hub entier (ISC-1080), ni aux projets archivés (ISC-1339) ;
#   · `person_id` : la semaine de quelqu'un (il participe OU organise ; côté
#     tâches, il est assigné). Borné aux membres de mes hubs ; il remplace « moi » ;
#   · `q` : le titre contient ; `project_ids` et `starred` : les projets que je
#     peux lire, jamais un autre ;
#   · `a_venir` : cette semaine, la suivante, puis quatre plus tard, à partir
#     d'AUJOURD'HUI et sous les mêmes filtres, sans les annulés ;
#   · `abonnements` : le flux iCal de chaque hub, filtres compris (le jeton est
#     celui que l'écran v1 montrait déjà). Le jeton est permanent : il n'est rendu
#     qu'à la session de l'écran, jamais à un jeton Bearer, et jamais pour un hub
#     dont la personne filtrée n'est pas membre (le flux ignorerait le filtre).
class AgendaPersonnel
  SCOPES = %w[tout moi].freeze
  SHOWS = %w[events tasks events_tasks].freeze
  TRANSVERSAL = "transversal"
  MAX_JOURS = 62 # un mois affiché déborde sur deux semaines ; jamais une année d'un coup
  # La vue « Année » (demande du Semisto Day du 18/12/2026) : une année civile d'un coup, mais sans les
  # tâches ni les occurrences des réunions fréquentes (`year_highlights`). C'est la vue d'ensemble des temps forts, pas le détail.
  MAX_JOURS_ANNEE = 365
  A_VENIR_PROCHES = 40 # plafond de sûreté : quinze jours d'événements, jamais tout le hub
  A_VENIR_PLUS_TARD = 4

  attr_reader :user, :debut, :fin, :scope, :show

  def initialize(user, debut:, fin:, scope: "tout", show: nil, person_id: nil, q: nil, project_ids: nil, starred: false, avec_abonnements: false, visio_notes: false, annee: false, mail_hubs: [])
    @user = user
    @annee = annee ? true : false
    # Le jeton iCal est PERMANENT : il ne sort que vers la session de l'écran, jamais vers un jeton Bearer.
    @avec_abonnements = avec_abonnements
    # The notes of an event (where a video link may live) are read on the meeting
    # page, which requires projecto: without it, only the location gives a link.
    @visio_notes = visio_notes
    # The hubs whose mail the reader may open: the meetings accepted there stand here too.
    @mail_hubs = mail_hubs
    @debut = debut
    @fin = [ fin, debut + (@annee ? MAX_JOURS_ANNEE : MAX_JOURS) ].min
    # Default without a remembered preference: events and dated tasks together (Agenda bascule).
    # The year view always reads events only.
    @show = @annee ? "events" : (SHOWS.include?(show) ? show : (user.view_preference("general").presence_in(SHOWS) || "events_tasks"))
    # Une personne choisie remplace « moi » : un seul filtre, deux portes (v1 #821).
    @person_id = person_id.presence && personnes.map(&:id).include?(person_id.to_i) ? person_id.to_i : nil
    @scope = @person_id ? "tout" : (SCOPES.include?(scope) ? scope : "tout")
    @q = q.to_s.strip.first(100)
    @projets_demandes = Array(project_ids).map(&:to_i).presence
    @starred = starred ? true : false
  end

  # Les gens de mes hubs : les seuls qu'on peut regarder.
  def personnes
    @personnes ||= User.where(id: Membership.where(hub_id: hubs.map(&:id)).select(:user_id)).par_nom.to_a
  end

  def filtre_personne_id = @person_id || (user.id if @scope == "moi")
  def filtres_serveur? = filtre_personne_id.present? || @q.present? || @projets_demandes.present? || @starred

  def hubs
    @hubs ||= user.memberships.includes(:hub).order(:created_at, :id).map(&:hub)
  end

  def as_json(*)
    evenements
    taches
    a_venir
    {
      debut: debut.iso8601, fin: fin.iso8601, scope: scope, show: show, date: Date.current.iso8601, annee: @annee,
      personne_id: @person_id, q: @q.presence, favoris: @starred,
      hubs: hubs.map { |h| { id: h.id, name: h.name } },
      poles: poles, evenements: evenements, taches: taches, conges: conges,
      # The year view does not show birthdays: a whole year of them is not sent for nothing.
      anniversaires: (@annee ? [] : anniversaires),
      invitations: invitations, invitations_a_venir: invitations_a_venir,
      total: total, a_venir: a_venir, abonnements: (@avec_abonnements ? abonnements : [])
    }
  end

  # Les filtres à proposer : les gens de mes hubs et les projets que je lis (un
  # seul appel, indépendant de la période).
  def filtres
    {
      personnes: personnes.map { |u| { id: u.id, name: u.display_name } },
      projets: hubs.flat_map { |hub| projets_lisibles(hub).includes(:pole).order(:name).map { |p| projet_filtre(p, hub) } }
                   .uniq { _1[:id] }
    }
  end

  def evenements
    @evenements ||= show == "tasks" ? [] : hubs.flat_map { |hub| evenements_du(hub) }
                                                .uniq { _1[:id] }
                                                .sort_by { |e| [ e[:starts_at], e[:id] ] }
  end

  # Les tâches datées de la période (couche optionnelle).
  def taches
    @taches ||= show == "events" ? [] : hubs.flat_map { |hub| taches_du(hub) }.uniq { _1[:id] }.sort_by { |t| [ t[:due_on], t[:id] ] }
  end

  # Les événements de la période si AUCUN filtre ne les retirait (ni personne,
  # ni recherche, ni projets, ni « moi ») : de quoi dire combien la vue en cache.
  def total
    return evenements.size unless filtres_serveur?

    @total ||= hubs.flat_map { |hub| period_events(hub, projets_lisibles(hub), filtre: false).pluck("recordings.id") }.uniq.size
  end

  # The meetings accepted from an email (`MailAgenda`). Neither in the overview of a
  # year, nor when the screen asks for a project or for someone else.
  def invitations = invitations_shown? ? mail_agenda.between(debut, fin) : []

  def invitations_a_venir
    today = Date.current
    next_week = today.end_of_week(:monday) + 7
    groups = { cette_semaine: [], semaine_prochaine: [], plus_tard: [] }
    return groups unless invitations_shown?

    mail_agenda.between(today, next_week).each do |i|
      day = [ Date.iso8601(i[:starts_at][0, 10]), today ].max
      groups[day <= next_week - 7 ? :cette_semaine : :semaine_prochaine] << i.merge(jour: day.iso8601)
    end
    later = mail_agenda.between(next_week + 1, today + 1.year, most: A_VENIR_PLUS_TARD * 4).reject { |i| i[:starts_at][0, 10] <= next_week.iso8601 }
    groups.merge(plus_tard: later.first(A_VENIR_PLUS_TARD).map { |i| i.merge(jour: i[:starts_at][0, 10]) })
  end

  # « À venir » : à partir d'aujourd'hui, sous les mêmes filtres que l'écran.
  def a_venir
    @a_venir ||= begin
      aujourdhui = Date.current
      fin_semaine = aujourdhui.end_of_week(:monday)
      fin_suivante = fin_semaine + 7
      groupes = { cette_semaine: [], semaine_prochaine: [], plus_tard: [] }
      if show != "tasks"
        proches, tard = [], []
        hubs.each do |hub|
          coordination = Project.accessible_to(user, hub).pluck(:id).to_set
          base = base_evenements(hub, selection(hub), fenetre: aujourdhui..fin_suivante).where("se.cancelled_at IS NULL")
          proches += base.reorder("se.starts_at ASC", "recordings.id ASC").limit(A_VENIR_PROCHES).map { evenement(_1, hub, coordination) }
          loin = base_evenements(hub, selection(hub), fenetre: (fin_suivante + 1)..(aujourdhui + 1.year)).where("se.cancelled_at IS NULL")
                   .where("se.starts_at > ?", fin_suivante.end_of_day)
          tard += loin.reorder("se.starts_at ASC", "recordings.id ASC").limit(A_VENIR_PLUS_TARD).map { evenement(_1, hub, coordination) }
        end
        ordre = ->(e) { [ e[:starts_at], e[:id] ] }
        proches.uniq { _1[:id] }.sort_by(&ordre).first(A_VENIR_PROCHES).each do |e|
          jour = [ Date.iso8601(e[:starts_at][0, 10]), aujourdhui ].max
          groupes[jour <= fin_semaine ? :cette_semaine : :semaine_prochaine] << e.merge(jour: jour.iso8601)
        end
        tard.uniq { _1[:id] }.sort_by(&ordre).first(A_VENIR_PLUS_TARD).each { |e| groupes[:plus_tard] << e.merge(jour: e[:starts_at][0, 10]) }
      end
      groupes
    end
  end

  # #376, the hub page: the next events of ONE of my hubs, from today, under
  # none of the screen's filters and never a cancelled one. Same reading rule
  # and same door (`openable`, `website_url`) as « À venir ». Each event names
  # its pole ({key, label}), or nil for « Transversal ».
  def upcoming_for(hub, limit)
    return [] unless hubs.any? { _1.id == hub.id }

    today = Date.current
    coordination = Project.accessible_to(user, hub).pluck(:id).to_set
    base_evenements(hub, projets_lisibles(hub), fenetre: today..(today + 1.year), filtre: false)
      .where("se.cancelled_at IS NULL")
      .reorder("se.starts_at ASC", "recordings.id ASC").limit(limit)
      .map do |r|
        event = evenement(r, hub, coordination)
        event.merge(pole: (event[:pole] == TRANSVERSAL ? nil : @libelles[event[:pole]].slice(:key, :label)))
      end
  end

  # Le flux iCal de chaque hub, sous les filtres de l'écran. `poles` dit, pour
  # chaque clé de pastille, l'identifiant du pôle chez CE hub (le flux le lit tel
  # quel) : l'écran y ajoute les pastilles allumées.
  def abonnements
    @abonnements ||= begin
      jeton = user.signed_id(purpose: :calendar_feed)
      hubs.filter_map do |hub|
        # Le flux ignore une personne qui n'est pas membre du hub : il s'élargirait à tout le collectif.
        next if @person_id && !Membership.exists?(hub_id: hub.id, user_id: @person_id)

        ids = selection(hub).pluck(:id) if @projets_demandes || @starred
        next if ids && ids.empty?

        requete = { token: jeton, hub_id: hub.id, scope: (@scope == "moi" ? "mine" : "everyone"),
                    show: show, q: @q.presence, person_id: @person_id, project_ids: ids.presence }.compact
        { hub_id: hub.id, hub: hub.name,
          url: Rails.application.routes.url_helpers.calendar_feed_path(requete),
          poles: cles_de_poles_du(hub) }
      end
    end
  end

  # The link to join: the location's, or the notes' when the reader may read
  # them (`ScheduleEntry#meeting_url`), and only while it can still be joined.
  def lien_visio(entry)
    return nil if entry.cancelled? || entry.meeting_ended?

    @visio_notes ? entry.meeting_url : entry.location.to_s[%r{https?://[^\s]+}]
  end

  # The pole keys met so far (events and tasks already read), with label and
  # colour: the legend of what was returned, without reading every project.
  def poles_seen = (@libelles || {}).values

  private

  def invitations_shown?
    !@annee && show != "tasks" && @projets_demandes.nil? && !@starred && [ nil, user.id ].include?(filtre_personne_id)
  end

  def mail_agenda = @mail_agenda ||= MailAgenda.new(user, @mail_hubs, query: @q, mine: filtre_personne_id.present?)

  def projets_lisibles(hub)
    Project.readable_in_hub(user, hub).or(Project.academy_vitrine_in_hub(hub)).with_calendar
  end

  # Les projets lus sous les filtres de projet (jamais un id que je ne lis pas).
  def selection(hub)
    projets = projets_lisibles(hub)
    projets = projets.where(id: @projets_demandes) if @projets_demandes
    projets = projets.where(id: ProjectMembership.where(user: user, starred: true).select(:project_id)) if @starred
    projets
  end

  def projet_filtre(projet, hub)
    { id: projet.id, name: projet.name, hub_id: hubs.any? { _1.id == projet.hub_id } ? projet.hub_id : hub.id,
      pole: cle_de_pole(projet.pole, hub), archived: projet.archived?,
      favori: favoris.include?(projet.id) }
  end

  def favoris
    @favoris ||= ProjectMembership.where(user: user, starred: true).pluck(:project_id).to_set
  end

  def cles_de_poles_du(hub)
    hub.poles.where(enabled: true).to_h { |pole| [ pole.canonical_key.presence || "pole-#{pole.id}", pole.id.to_s ] }.merge(TRANSVERSAL => "none")
  end

  # Les événements du hub : `filtre: false` les lit sans personne, recherche ni
  # « moi » (le compte de ce que la vue cache).
  def base_evenements(hub, projets, fenetre: debut..fin, filtre: true)
    rel = Recording.on_hub_calendar_for(user, hub).active.not_in_cancelled_activity
                   .where(recordable_type: "ScheduleEntry", bucket_id: projets.select(:id))
                   .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
                   .where("se.starts_at IS NOT NULL")
                   .where("se.recurrence_role != 'series'")
                   .where("se.starts_at <= :fin AND COALESCE(se.ends_at, se.starts_at) >= :debut",
                          fin: fenetre.last.end_of_day, debut: fenetre.first.beginning_of_day)
                   .preload(bucket: [ :pole, :training_type ], recordable: [ :pole, :organizers, :participants, :rich_text_notes ])
    return rel unless filtre

    if filtre_personne_id
      rel = rel.where(
        "EXISTS (SELECT 1 FROM schedule_entry_participants sep WHERE sep.schedule_entry_id = se.id AND sep.user_id = :u) " \
        "OR EXISTS (SELECT 1 FROM schedule_entry_organizers seo WHERE seo.schedule_entry_id = se.id AND seo.user_id = :u)",
        u: filtre_personne_id
      )
    end
    rel = rel.where("recordings.title ILIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(@q)}%") if @q.present?
    rel
  end

  def evenements_du(hub)
    coordination = Project.accessible_to(user, hub).pluck(:id).to_set
    period_events(hub, selection(hub)).map { |r| evenement(r, hub, coordination) }
  end

  # The events of the displayed period, read by both the list and `total`: what the filters hide is their
  # difference, so the year's own rule must apply to the two alike.
  def period_events(hub, projets, filtre: true)
    rel = base_evenements(hub, projets, filtre: filtre)
    @annee ? year_highlights(rel) : rel
  end

  # The year leaves out what comes back every month or more often: it would drown the highlights. A yearly
  # event, or one every two months or more (a quarterly Semisto Day), is a highlight and stays.
  def year_highlights(rel)
    rel.where(<<~SQL.squish)
      se.recurrence_role = 'standalone' OR EXISTS (
        SELECT 1 FROM schedule_entries serie
        WHERE serie.id = se.series_id
          AND (serie.recurrence = 'yearly'
               OR (serie.recurrence = 'monthly_custom'
                   AND COALESCE(serie.recurrence_config->>'interval', '1') NOT IN ('', '0', '1'))))
    SQL
  end

  # Une tâche est un engagement interne en cours : les projets ACTIFS où j'ai un
  # rôle (`calendar_targets_for`), jamais tout le hub ni les projets rangés.
  def taches_du(hub)
    ids = Project.calendar_targets_for(user, hub).where(id: selection(hub).select(:id)).select(:id)
    rel = Recording.visible_to(user, hub).active
                   .where(recordable_type: "Todo", bucket_id: ids)
                   .joins("JOIN todos t ON t.id = recordings.recordable_id")
                   .where("t.due_on BETWEEN ? AND ?", debut, fin).where("t.completed = ?", false)
                   .preload(bucket: :pole)
    rel = rel.where("EXISTS (SELECT 1 FROM todo_assignments ta WHERE ta.todo_id = t.id AND ta.user_id = ?)", filtre_personne_id) if filtre_personne_id
    rel = rel.where("recordings.title ILIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(@q)}%") if @q.present?
    todos = Todo.where(id: rel.select(:recordable_id)).index_by(&:id)
    rel.map do |r|
      projet = r.bucket
      { id: r.id, title: r.title, due_on: todos[r.recordable_id]&.due_on&.iso8601, project: projet.name, project_id: projet.id,
        hub_id: hubs.any? { _1.id == projet.hub_id } ? projet.hub_id : hub.id, pole: cle_de_pole(projet.pole, hub) }
    end.select { _1[:due_on] }
  end

  def evenement(recording, hub, coordination)
    e = recording.recordable
    projet = recording.bucket
    ouvrable = coordination.include?(projet.id) || !projet.academy?
    site = (UrlWeb.sure(projet.training_type&.website_url) if projet.academy?) # un lien seulement vers une adresse http(s)
    organisateurs = e.organizers.to_a
    {
      id: recording.id, title: recording.title,
      starts_at: e.starts_at.iso8601, ends_at: e.ends_at&.iso8601, all_day: !!e.all_day,
      location: e.location.presence, cancelled: e.cancelled?,
      project: projet.name, project_id: projet.id, archived: projet.archived?,
      # Le hub du projet, sauf s'il n'est pas le mien (projet builder) : alors
      # celui depuis lequel je le vois, comme « Mes tâches ».
      hub_id: hubs.any? { _1.id == projet.hub_id } ? projet.hub_id : hub.id,
      # Calendrier unique (2026-12-15) : le pôle posé sur l'événement, sinon celui de son projet
      # (séances Academy, événements pas encore réunis).
      pole: cle_de_pole(pole_de(e, projet), hub),
      organizers: organisateurs.map(&:display_name),
      participants: e.participants.size,
      # Organisateurs et participants sont deux listes : les personnes distinctes, pour le « +N » des avatars (#381).
      people_count: (organisateurs.map(&:id) | e.participants.map(&:id)).size,
      # Les visages de la vignette : organisateurs d'abord, puis participants, sans doublon. Un événement sans
      # organisateur montre quand même qui vient (Michael, 2026-12-16).
      people: (organisateurs | e.participants.to_a).map(&:display_name),
      en_cours: e.ongoing?,
      # Started and not finished (`meeting_running?`). Distinct from `en_cours`,
      # which is the clock window and is never true for an all-day event: a
      # meeting started before its planned days still reads as live.
      reunion_en_cours: e.meeting_running? && !e.cancelled?,
      # Marked over before its planned end (« Terminer la réunion »).
      ended: e.meeting_ended?,
      mine: e.participants.any? { _1.id == user.id },
      organizes: organisateurs.any? { _1.id == user.id },
      openable: ouvrable, website_url: (ouvrable ? nil : site),
      # Same door as « Modifier » on the event: the week grid is draggable only then.
      can_write: projet.writable_by?(user),
      # The video link of the meeting page (`MeetingPageResource#video_url`): only
      # while the meeting can still be joined, and only for an event whose page
      # the reader may open. Read in the notes only for a projecto reader.
      video_url: (lien_visio(e) if ouvrable)
    }
  end

  # Le pôle d'un événement : le sien, sinon celui de son projet.
  def pole_de(entry, projet) = entry.pole || projet.pole

  # La clé de pastille d'un pôle, la même d'un hub à l'autre (« Academy » de
  # Wallonie et de Catalunya s'allument ensemble) : sa clé canonique s'il est
  # activé, « pole-<id> » pour un pôle propre au hub, sinon « Transversal ».
  def cle_de_pole(pole, hub)
    # Un pôle propre au hub (sans clé canonique) garde sa pastille, comme en v1.
    cle = (pole.canonical_key.presence || "pole-#{pole.id}" if pole&.enabled? && pole.hub_id == hub.id)
    cle ||= TRANSVERSAL
    @libelles ||= {}
    @libelles[cle] ||= { key: cle,
                         label: cle == TRANSVERSAL ? I18n.t("ui.cal_hub_transversal") : pole.label,
                         color: ApplicationController.helpers.pole_color_of(cle == TRANSVERSAL ? nil : pole) }
    cle
  end

  # Les pastilles présentes dans la période, dans l'ordre canonique, puis
  # « Transversal ».
  def poles
    evenements
    taches
    # Une pastille par pôle des projets que je lis (comme la v1), même sans événement
    # dans la période : son compteur dit zéro, et on peut l'allumer ou l'éteindre.
    hubs.each { |hub| projets_lisibles(hub).includes(:pole).each { cle_de_pole(_1.pole, hub) } }
    cles = (@libelles || {}).keys
    ordre = Pole::CANONICAL_KEYS + [ TRANSVERSAL ]
    cles.sort_by { |k| ordre.index(k) || ordre.size }.map { @libelles[_1] }
  end

  def conges
    hubs.flat_map do |hub|
      jours = hub.training_holidays.where(date: debut..fin).to_a
      TrainingHoliday.ranges(jours).map { |du, au, label| { hub_id: hub.id, du: du.iso8601, au: au.iso8601, label: label } }
    end
  end

  def anniversaires
    gens = User.where(id: Membership.where(hub_id: hubs.map(&:id)).select(:user_id)).where(kind: "human")
    User.birthdays_by_day(gens, debut..fin).flat_map do |jour, personnes|
      personnes.map { |p| { date: jour.iso8601, name: p.display_name } }
    end.sort_by { _1[:date] }
  end
end
