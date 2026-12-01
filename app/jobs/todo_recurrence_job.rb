# #601 — le battement des to-dos récurrentes (Basecamp art. 1077).
#
# Une fois par jour, chaque série vivante fait naître son occurrence suivante SI
# la précédente est échue. Pas de génération à l'achèvement : c'est ce qui permet
# à une occurrence oubliée de devenir « en retard » quand la suivante arrive,
# plutôt que de s'évaporer parce que personne ne l'a cochée.
#
# Idempotent par construction : `TodoSeries#advance!` ne crée rien tant que
# l'occurrence courante n'est pas échue, et refuse une seconde occurrence à la
# même date. Le relancer dans la journée ne double donc rien.
#
# Fuseau : la prod tourne en TZ système UTC ; `Date.current` suit `Time.zone`
# (Rails), c'est donc bien le jour applicatif qui décide, pas celui du serveur.
class TodoRecurrenceJob < ApplicationJob
  queue_as :default

  def perform(on: Date.current)
    live_series.each do |recording|
      TodoSeries.new(recording.recordable).advance!(today: on)
    end
  end

  private

  # Les séries dont le recording est actif (ni corbeille ni archive) — une série
  # jetée cesse de battre, ses occupations futures étant déjà parties avec elle.
  def live_series
    Recording.active
             .where(recordable_type: "Todo")
             .joins("JOIN todos t ON t.id = recordings.recordable_id")
             .where("t.recurrence_role = ? AND t.recurrence <> ?", "series", "none")
             .includes(:recordable)
  end
end
