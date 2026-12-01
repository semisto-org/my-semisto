module Academio
  # L'ARGENT EN RETARD (refonte, étape 6 — 2026-10-16 ; design « Périmètre de
  # Terranova », rubrique Argent, inspirée de Stripe : « encaissé, attendu, en
  # retard »).
  #
  # Une inscription (place prise ou attendue) est EN RETARD quand ce qu'elle
  # doit encore aurait déjà dû arriver :
  #   — l'acompte manque et la réservation courte de 24 h est passée
  #     (`Participant#seat_held?` faux) : la même règle qu'« Aujourd'hui » ;
  #   — ou la session a commencé et le solde n'est pas réglé.
  # Le reste est ATTENDU : il n'est pas encore exigible. Rien n'est stocké.
  # Une activité annulée n'a aucun retard : elle n'attend rien (2026-10-21).
  class LatePayments
    Late = Data.define(:cents, :count)

    # { activity_id => Late } — seulement les sessions qui ont du retard.
    def self.by_activity(activities, now: Time.current)
      activities = Array(activities)
      return {} if activities.empty?

      by_id = activities.index_by(&:id)
      Recording.active.not_in_cancelled_activity
               .where(recordable_type: "Participant", bucket_id: by_id.keys)
               .joins("JOIN participants p ON p.id = recordings.recordable_id")
               .where(p: { status: SeatCounts::ENROLLED_STATUSES })
               .preload(recordable: [ :payments, :participant_category, :registration_packs ])
               .group_by(&:bucket_id)
               .each_with_object({}) do |(activity_id, recs), acc|
                 late = recs.map(&:recordable).filter_map { |pa| late_cents(pa, by_id[activity_id], now) }
                 acc[activity_id] = Late.new(cents: late.sum, count: late.size) if late.any?
               end
    end

    def self.late_cents(participant, activity, now)
      due = participant.expected_cents - participant.paid_cents
      return nil unless due.positive?

      started = activity.starts_on.present? && activity.starts_on <= now.to_date
      deposit_late = participant.awaiting_deposit? && !participant.seat_held?(now)
      due if started || deposit_late
    end
  end
end
