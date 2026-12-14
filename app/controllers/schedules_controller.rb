class SchedulesController < ApplicationController
  # The per-project iCal feed is token-authed (no session): external clients
  # (HEY/Google/Apple/Outlook) poll it without cookies. Mirror CalendarController
  # so the guards don't 302 the feed to the login page (ISC-20 / ISC-170).
  allow_unauthenticated_access only: :ical
  before_action :require_hub, except: :ical

  SHOWS = %w[events events_tasks].freeze

  # Michael, 2026-10-29 — le calendrier de projet n'est plus un écran : tout se
  # concentre sur le calendrier du hub, filtré sur CE projet (`Tool::OFF_TAB_KINDS`).
  # Les liens qui y menaient (fil d'ariane d'un événement, « ← Calendrier »,
  # La totale, la recherche, un favori) arrivent donc au bon endroit sans
  # qu'aucun n'ait à changer. La garde d'accès reste celle du recording. Le
  # jour visé (`start`, posé après la création ou l'édition d'un événement)
  # devient la semaine affichée (la vue par défaut de l'Agenda React, #381).
  def show
    schedule = visible_recording!("Schedule", params[:id])
    start = (Date.parse(params[:start].to_s) rescue nil)
    month = start&.strftime("%Y-%m")
    # Le calendrier du hub est l'Agenda React, filtré sur CE projet (celui du recording que la garde vient de
    # lire, jamais celui de la requête) et sur la semaine du jour visé. `?ancienne=1` et la prise d'identité gardent la v1.
    return if redirige_ecran_du_hub_vers_react(id: schedule.id, date: start&.iso8601, projets: schedule.bucket_id)

    redirect_to calendar_path({ project_ids: [ schedule.bucket_id ], month: month, ancienne: params[:ancienne].presence }.compact)
  end

  # Subscribable per-project iCal feed (ISC-170). Token-authed (no session) so
  # HEY/Google/Apple/Outlook can poll it. `show=events_tasks` adds dated to-dos.
  def ical
    user = params[:token].present? ? User.find_signed!(params[:token], purpose: :calendar_feed) : Current.user
    return head(:not_found) unless user

    schedule = Recording.joins(:bucket).find_by(id: params[:id])
    return head(:not_found) unless schedule && user.hubs.exists?(id: schedule.bucket.hub_id)

    Current.user = user
    Current.hub  = schedule.bucket.hub
    show = SHOWS.include?(params[:show]) ? params[:show] : "events"
    # #825 — le flux iCal obéit au MÊME réglage que l'écran. Sans ça, un
    # calendrier « événements seuls » recrachait les tâches datées dès qu'on
    # s'abonnait avec `show=events_tasks` — l'URL est publique et devinable, le
    # réglage aurait été contournable par le paramètre.
    outil = schedule.tool_instance
    show = "events" if outil && !outil.show_dated_todos?

    recordings = event_feed_recordings(schedule).to_a
    if show == "events_tasks"
      recordings += todo_feed_recordings(schedule.bucket).to_a
      recordings += card_feed_recordings(schedule.bucket).to_a # ISC-132
    end
    render plain: IcalFeed.new(name: schedule.title, recordings: recordings).to_s, content_type: "text/calendar"
  rescue ActiveSupport::MessageVerifier::InvalidSignature, ActiveRecord::RecordNotFound
    head :not_found
  end

  private

  # ── iCal helpers ────────────────────────────────────────────────────────────
  def event_feed_recordings(schedule)
    # Series parent carries the RRULE; its generated instances are skipped to
    # avoid duplication in subscribing clients.
    schedule.children.where(recordable_type: "ScheduleEntry").active
            .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
            .where("se.recurrence_role != ?", "instance")
            .where("se.starts_at IS NOT NULL")
            .preload(:recordable)
  end

  def todo_feed_recordings(project)
    visible_recordings.active
             .where(recordable_type: "Todo", bucket_id: project.id)
             .joins("JOIN todos t ON t.id = recordings.recordable_id")
             .where("t.due_on IS NOT NULL").where("t.completed = ?", false)
             .preload(:recordable)
  end

  # ISC-132 — cartes datées et ouvertes du projet, pour le flux iCal « Événements
  # + tâches ». Miroir exact de `todo_feed_recordings`, l'état « ouvert » étant ici
  # « pas dans la colonne Terminé » (ISC-122).
  def card_feed_recordings(project)
    visible_recordings.active
             .where(recordable_type: "Card", bucket_id: project.id)
             .joins("JOIN cards c ON c.id = recordings.recordable_id")
             .where("c.due_on IS NOT NULL")
             .preload(:recordable, parent: :recordable)
             .reject { |r| r.recordable.done? }
  end
end
