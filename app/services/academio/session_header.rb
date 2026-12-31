module Academio
  # L'EN-TÊTE D'UNE SESSION (refonte, étape 6 — 2026-10-16). La page de l'outil
  # « Formation » et ses sous-pages (présences, retours, documents, messages,
  # réponses, bilan) partagent désormais un en-tête et une barre d'onglets : on
  # change d'onglet, on ne quitte pas la session (design « Périmètre de
  # Terranova », écran 2 — inspiré de Luma). Ce qu'il affiche se calcule ICI,
  # une fois, pour toutes les pages : l'état du parcours, le remplissage,
  # l'encaissé, et les chiffres que portent les onglets.
  #
  # Les définitions sont celles qui existent déjà, jamais une copie : les places
  # prises de `SeatCounts` (#1077), le solde de `ActivityFinancialReport` (#1017),
  # le compte de documents de `TrainingDocuments`.
  class SessionHeader
    attr_reader :list, :activity

    def initialize(list)
      @list = list
      @activity = list.bucket
    end

    def formation? = activity.academy?

    def participants
      @participants ||= list.children.where(recordable_type: "Participant").active
                            .includes(recordable: [ :payments, :participant_category, :registration_packs, { payment_plan: { payment_installments: :payment } } ])
                            .map(&:recordable)
    end

    def enrolled = participants.select { |pa| SeatCounts::ENROLLED_STATUSES.include?(pa.status) }

    def seats = @seats ||= SeatCounts.from(participants)

    # La capacité : les places déclarées, sinon la somme des quotas des tarifs
    # (même repli que `AcademioHelper#academy_capacity`) ; nil = illimitée.
    def capacity
      return @capacity if defined?(@capacity)

      seats = activity.max_participants.to_i
      quota = list.children.where(recordable_type: "ParticipantCategory").active
                  .joins("JOIN participant_categories pc ON pc.id = recordings.recordable_id")
                  .sum(Arel.sql("COALESCE(pc.quota, 0)"))
      @capacity = seats.positive? ? seats : (quota.positive? ? quota : nil)
    end

    def paid_cents = @paid_cents ||= enrolled.sum(&:paid_cents)
    def expected_cents = @expected_cents ||= enrolled.sum(&:expected_cents)

    def finances = @finances ||= ActivityFinancialReport.for(activity)
    def stage = @stage ||= activity.academy_stage(closed: finances.contribution&.closed?)

    def facilitators = @facilitators ||= activity.facilitators.to_a

    # Les séances de la session, annulées exclues (#1161), dans l'ordre du temps.
    def class_sessions
      @class_sessions ||= Recording.active.without_cancelled_events
                            .where(recordable_type: "ScheduleEntry", bucket_id: activity.id)
                            .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
                            .where("se.starts_at IS NOT NULL")
                            .order(Arel.sql("se.starts_at ASC"))
                            .preload(:recordable)
                            .to_a
    end

    # La séance du jour, s'il y en a une : le Jour J s'annonce dans l'en-tête.
    def class_session_today
      today = Date.current
      class_sessions.find { |rec| (rec.recordable.starts_at.to_date..(rec.recordable.ends_at || rec.recordable.starts_at).to_date).cover?(today) }
    end

    # « Partira tout seul » : la prochaine date de chaque e-mail automatique.
    def upcoming_emails
      @upcoming_emails ||= UpcomingEmails.for(activity, sessions: class_sessions.map(&:recordable), participants: participants)
    end

    # Les tâches encore à faire de la session (onglet « Tâches ») ; nil sans
    # outil To-dos, pour que l'onglet ne porte pas un « 0 » trompeur.
    def open_tasks_count
      return nil unless Academio::SessionTasks.todoset(activity)

      Recording.active.where(bucket_id: activity.id, recordable_type: "Todo")
               .joins("JOIN todos t ON t.id = recordings.recordable_id").where(t: { completed: false })
               .where.not(parent_id: Recording.where(bucket_id: activity.id, recordable_type: "Todo").select(:id))
               .count
    end

    def documents_count = TrainingDocuments.counts_for([ activity.id ]).fetch(activity.id, 0)
    # Les envois automatiques + les emails écrits aux participant·es (2026-10-24).
    def emails_count = AcademyEmailDelivery.where(participant_id: participants.map(&:id)).count + activity.training_messages.count

    # La porte « Réponses » s'ouvre si le type pose une question libre (2026-10-09)
    # ou dès la première inscription en ligne, à qui l'on demande toujours comment
    # elle a connu la formation (2026-12-24).
    def answers_count
      answered = participants.count { |pa| pa.registration_answer.present? || pa.referral_channels.present? }
      answered if answered.positive? || activity.training_type&.registration_question.present? ||
                  participants.any?(&:referral_channels)
    end
  end
end
