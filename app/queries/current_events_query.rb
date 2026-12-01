# ISC-1266→1267 (#1256) — « QUEL ÉVÉNEMENT EST EN COURS POUR MOI, MAINTENANT ? »
#
# Une seule question, un seul endroit. Le bouton flottant de la My Bar est rendu
# sur CHAQUE page de l'app : la règle ne pouvait pas vivre dans une vue, ni être
# recopiée entre le rendu initial et le contrôleur Stimulus qui la réévalue au
# fil des minutes. Elle est donc ici, et elle répond deux choses de la même
# mesure :
#
#   * `#windows` — toutes les fenêtres « en cours » de la JOURNÉE COURANTE, en
#     ISO 8601, que le serveur rend au chargement pour que l'horloge locale
#     décide ensuite sans un seul aller-retour réseau (ISC-1272) ;
#   * `#current` — celle qui couvre l'instant demandé, et elle seule (ISC-1270).
#
# UNE SEULE REQUÊTE SQL (ISC-1274). Les identifiants de participation et
# d'organisation sont des SOUS-REQUÊTES, jamais deux `pluck` : ce code est sur le
# chemin de rendu de toutes les pages de l'application, et un aller-retour de
# plus s'y paierait partout. Un banc les compte (`current_event_button_test`).
#
# LE FUSEAU EST CELUI DE L'APPLICATION, JAMAIS CELUI DU PROCESSUS. Le conteneur
# de production tourne en `TZ=UTC` ; `Date#to_time` y décalerait les bornes d'une
# journée « toute la journée » de deux heures l'été, et le bouton d'une journée
# de terrain s'allumerait à 2 h du matin. Tout passe par `in_time_zone`.
class CurrentEventsQuery
  # La durée par défaut d'un événement sans fin déclarée (ISC-1267).
  DUREE_PAR_DEFAUT = 1.hour

  # On rejoint une réunion en arrivant, pas à la seconde exacte : le bouton
  # s'allume 20 minutes avant le début (décision Michael, 2026-09-16).
  AVANCE = 20.minutes

  # Ce que la vue a besoin de savoir d'un événement en cours. Pas un
  # `ScheduleEntry` : l'`id` est celui du RECORDING (c'est lui que
  # `schedule_entry_path` prend), et les bornes sont déjà calculées.
  Fenetre = Data.define(:recording_id, :title, :starts_at, :opens_at, :closes_at)

  def initialize(user:, hub:, now: Time.current)
    @user = user
    @hub = hub
    @now = now.in_time_zone
  end

  # Les fenêtres du jour ENCORE OUVRABLES à l'instant demandé — en cours, ou à
  # venir dans la journée — de l'événement commencé LE PLUS RÉCEMMENT au plus
  # ancien. Une fenêtre déjà refermée est écartée : elle ne rouvrira pas, et la
  # rendre n'ajouterait que du poids au HTML de chaque page.
  #
  # L'ordre EST la règle d'arbitrage d'ISC-1270 : quand deux événements se
  # chevauchent, c'est le premier de cette liste qui gagne — côté serveur comme
  # dans le contrôleur Stimulus, qui prend le premier qui couvre l'instant.
  def windows
    return @windows if defined?(@windows)
    return @windows = [] if @user.nil? || @hub.nil?

    @windows = lignes.filter_map { |ligne| fenetre(*ligne) }
                     .reject { |f| f.closes_at <= @now } # déjà refermée : elle ne rouvrira pas
                     .sort_by { |f| -f.starts_at.to_i }
  end

  # L'événement en cours MAINTENANT, ou `nil`. Un seul, jamais une pile.
  def current = windows.find { |f| f.opens_at <= @now && @now < f.closes_at }

  private

  # ── LA REQUÊTE ──────────────────────────────────────────────────────────────
  #
  # `Recording.visible_to` porte à lui seul l'isolation de hub ET l'accès projet
  # (ISC-1266) : un événement d'un autre hub, ou d'un projet `invite_only` où ce
  # lecteur n'est pas invité, n'entre jamais. C'est le scope des LISTES de la
  # spine — pas `openable_by`, qui ouvre en lecture tout projet actif du hub
  # (#1170) et ferait clignoter le bouton d'une réunion à laquelle on ne
  # participe pas, dans un projet qu'on ne fréquente pas.
  #
  # `.active` écarte l'archivé et la corbeille. `without_cancelled_events` écarte
  # les annulés (même arbitrage qu'ISC-1040 pour le bandeau imminent : envoyer
  # quelqu'un à une réunion qui n'a pas lieu est pire que se taire) et
  # `not_in_cancelled_activity` les événements d'une activité Academy annulée.
  def lignes
    Recording.visible_to(@user, @hub)
             .active
             .without_cancelled_events
             .not_in_cancelled_activity
             .without_series_rules # l'occurrence du jour, jamais la règle de la série
             .where(recordable_type: "ScheduleEntry")
             .joins("INNER JOIN schedule_entries ON schedule_entries.id = recordings.recordable_id")
             .where(mes_evenements, @user.id, @user.id)
             .where.not(schedule_entries: { starts_at: nil })
             .where(chevauche_la_journee, fin_de_journee, debut_de_journee)
             .pluck(
               "recordings.id", "recordings.title",
               "schedule_entries.starts_at", "schedule_entries.ends_at",
               "schedule_entries.all_day",
               "schedule_entries.meeting_started_at", "schedule_entries.meeting_ended_at"
             )
  end

  # LE PUBLIC : participants ∪ organisateurs (ISC-1266). Un organisateur n'est
  # pas toujours listé comme participant, et il serait absurde qu'il soit le seul
  # à ne pas avoir le bouton. Un `UNION` en SOUS-REQUÊTE, et non deux `pluck` :
  # le dédoublonnage est dans l'opérateur, et la mesure reste en un aller-retour.
  # Les noms de tables sont des littéraux, l'identifiant est un paramètre lié —
  # rien d'interpolé, donc rien qui puisse se périmer en injection.
  def mes_evenements
    "schedule_entries.id IN (" \
      "SELECT schedule_entry_id FROM schedule_entry_participants WHERE user_id = ? " \
      "UNION " \
      "SELECT schedule_entry_id FROM schedule_entry_organizers WHERE user_id = ?)"
  end

  # BORNÉE À LA JOURNÉE COURANTE (ISC-1274) : un événement n'entre que s'il
  # CHEVAUCHE aujourd'hui. Écrit en chevauchement plutôt qu'en « commence
  # aujourd'hui » pour que le deuxième jour d'un séjour de trois jours allume le
  # bouton lui aussi — c'est précisément le cas d'usage « journée de terrain ».
  def chevauche_la_journee
    "schedule_entries.starts_at <= ? AND " \
      "COALESCE(schedule_entries.ends_at, schedule_entries.starts_at) >= ?"
  end

  def debut_de_journee = @now.beginning_of_day
  def fin_de_journee = @now.end_of_day

  # ── LES BORNES D'UNE FENÊTRE (ISC-1267) ─────────────────────────────────────
  def fenetre(recording_id, title, starts_at, ends_at, all_day, meeting_started_at, meeting_ended_at)
    # RÉUNION MARQUÉE TERMINÉE (Michael, 2026-10-28) : plus de bouton « en
    # cours » ni de boule sur « Agenda », même si l'heure de fin prévue n'est
    # pas encore passée — on ne rejoint pas une réunion close.
    return nil if meeting_ended_at.present?

    debut = starts_at.in_time_zone
    fin = ends_at&.in_time_zone

    if all_day
      # « Toute la journée » : la journée entière, de 00:00 à 23:59. Les vingt
      # minutes d'avance n'ont aucun sens ici et ne s'y appliquent pas. Un
      # all-day de plusieurs jours couvre chacun de ses jours.
      ouverture = debut.beginning_of_day
      fermeture = (fin || debut).end_of_day
    else
      ouverture = debut - AVANCE
      fermeture = fin || (debut + DUREE_PAR_DEFAUT)
    end

    # RÉUNION EXPLICITEMENT EN COURS : la fenêtre se prolonge tant qu'elle
    # tourne, PLAFONNÉE À LA FIN DE LA JOURNÉE. Un « Démarrer la réunion » cliqué
    # et jamais terminé ne laisse pas un bouton battre pour l'éternité.
    if meeting_started_at.present? && meeting_ended_at.nil?
      fermeture = [ fermeture, fin_de_journee ].max
    end

    return nil if fermeture <= ouverture

    Fenetre.new(recording_id:, title: title.to_s, starts_at: debut, opens_at: ouverture, closes_at: fermeture)
  end
end
