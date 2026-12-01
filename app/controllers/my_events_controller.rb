class MyEventsController < ApplicationController
  before_action :require_hub

  # 2026-10-28 (Michael) — la page « Mes événements » faisait doublon avec la
  # vue Agenda du calendrier : elle est supprimée et `/my/events` mène à
  # `/calendar` (config/routes.rb). Il reste le panneau de la My Bar.

  # Le panneau ancré à la barre du bas. Portée relevée chez eux le 2026-08-01 :
  # leur panneau dit « No events in the next 7 days » — c'est la SEMAINE qui
  # vient, pas tout l'avenir. Le reste est derrière « Voir tout ».
  def tray
    ids = ScheduleEntryParticipant.where(user: Current.user).pluck(:schedule_entry_id)
    horizon = 7.days.from_now.end_of_day
    @recordings = visible_recordings.active
                           .not_in_cancelled_activity # #995
                           .without_series_rules # la règle doublait sa première occurrence
                           .where(recordable_type: "ScheduleEntry", recordable_id: ids)
                           .preload(:recordable, :bucket)
                           .select { |r| r.recordable.starts_at&.between?(Time.current.beginning_of_day, horizon) }
                           .sort_by { |r| r.recordable.starts_at }
                           .first(6)
    render layout: false
  end
end
