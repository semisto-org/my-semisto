module Academio
  # LES PLACES PRISES — définition UNIQUE, partagée par les trois surfaces qui les
  # annoncent (#1077) : l'en-tête de l'outil Formation, le Remplissage d'Academio, et
  # l'API qui les sert. Elle tient en une phrase : **une place n'est prise que
  # lorsque l'acompte est reçu.**
  #
  # Avant, « inscrits » comptait les `registered|confirmed` — une inscription sans le
  # moindre euro pesait donc autant qu'une inscription réglée, et une formation
  # s'annonçait pleine avec des places que personne n'avait payées. Les inscriptions
  # en attente d'acompte ne DISPARAISSENT pas pour autant : elles se comptent à côté,
  # parce qu'elles appellent une relance, pas un oubli.
  #
  # Trois copies de cette règle finiraient par dire trois chiffres différents de la
  # même formation — même argument que `Academio::ActivityFinancialReport`.
  class SeatCounts
    ENROLLED_STATUSES = %w[registered confirmed].freeze

    Counts = Struct.new(:taken, :awaiting, :held, keyword_init: true) do
      # Ce que le formulaire public doit considérer comme occupé : les places prises
      # PLUS les réservations courtes en cours (quelqu'un est peut-être en train de payer).
      def occupied = taken + held
    end

    # { activity_id => Counts } — une passe, participants et paiements préchargés.
    def self.by_activity(activity_ids, now: Time.current)
      ids = Array(activity_ids)
      return {} if ids.empty?

      grouped = Recording.active
                         .where(recordable_type: "Participant", bucket_id: ids)
                         .joins("JOIN participants p ON p.id = recordings.recordable_id")
                         .where(p: { status: ENROLLED_STATUSES })
                         .preload(recordable: [ :payments, :participant_category, :registration_packs ])
                         .group_by(&:bucket_id)

      ids.index_with do |id|
        people = (grouped[id] || []).map(&:recordable)
        Counts.new(taken: people.count(&:seat_taken?),
                   awaiting: people.count(&:awaiting_deposit?),
                   held: people.count { |pa| pa.seat_held?(now) })
      end
    end

    def self.for(activity, now: Time.current) = by_activity([ activity.id ], now: now).fetch(activity.id)

    # Le même compte, mais sur une liste de participants DÉJÀ chargée (l'écran de
    # l'outil Formation les a sous la main : les recompter en base serait absurde).
    def self.from(participants, now: Time.current)
      alive = participants.select { |pa| ENROLLED_STATUSES.include?(pa.status) }
      Counts.new(taken: alive.count(&:seat_taken?),
                 awaiting: alive.count(&:awaiting_deposit?),
                 held: alive.count { |pa| pa.seat_held?(now) })
    end
  end
end
