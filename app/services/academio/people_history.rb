module Academio
  # L'HISTORIQUE DES PERSONNES DE L'ACADEMY (refonte, étape 6 — 2026-10-16 ;
  # design « Périmètre de Terranova », rubrique Personnes : « participant·es,
  # formateur·rices et lieux, avec l'historique de chacun : sessions suivies,
  # retours, solde dû »).
  #
  # Tout se calcule en lot pour une page de contacts, jamais une requête par
  # ligne. Les définitions sont celles qui existent : le dû d'une inscription
  # est `Participant#expected_cents` moins ce qui est payé, et il ne compte que
  # pour une place prise ou attendue (`SeatCounts::ENROLLED_STATUSES`) — la
  # liste d'attente ne doit rien.
  class PeopleHistory
    # 2026-10-27 (demande de Mohammad) — `recording` et `payment_plan` : la fiche
    # montre l'échéancier de chaque inscription et mène à « Encaisser ».
    Participation = Data.define(:project, :status, :paid_cents, :due_cents, :feedbacks, :recording, :payment_plan)
    Summary = Data.define(:sessions, :feedbacks, :due_cents)

    # projects : les sessions (projets kind academy) que la personne qui regarde
    # peut voir, archivées comprises — l'historique, c'est aussi le passé.
    def initialize(projects)
      @projects = projects
    end

    # { contact_id => [Participation] }, la session la plus récente d'abord.
    def participations(contact_ids)
      ids = Array(contact_ids)
      return {} if ids.empty?

      feedbacks = feedback_counts(ids)
      Recording.active.where(recordable_type: "Participant", bucket_id: @projects.select(:id))
               .joins("JOIN participants p ON p.id = recordings.recordable_id")
               .where(p: { contact_id: ids }).where.not(p: { status: "cancelled" })
               .preload(:bucket, recordable: [ :payments, :participant_category, :registration_packs, { payment_plan: { payment_installments: :payment } } ])
               .to_a
               .tap { |recs| Project.preload_academy_session_bounds(recs.map(&:bucket).uniq) }
               .map { |rec| participation(rec, feedbacks) }
               .group_by { |row| row.first }
               .transform_values { |rows| rows.map(&:last).sort_by { |pa| [ -(pa.project.academy_first_day || Date.new(0)).jd, pa.project.name ] } }
    end

    def summaries(contact_ids)
      participations(contact_ids).transform_values do |rows|
        Summary.new(sessions: rows.map(&:project).uniq.size, feedbacks: rows.sum(&:feedbacks), due_cents: rows.sum(&:due_cents))
      end
    end

    # { contact_id => [Project] } — les sessions que la personne anime.
    def facilitations(contact_ids = nil)
      wanted = contact_ids && Array(contact_ids).to_set
      projects = @projects.where("jsonb_array_length(projects.facilitator_ids) > 0").includes(:training_type, :training_location).to_a
      Project.preload_academy_session_bounds(projects)
      projects.each_with_object(Hash.new { |h, k| h[k] = [] }) do |project, acc|
        project.facilitator_ids.each { |id| acc[id] << project if wanted.nil? || wanted.include?(id) }
      end.transform_values { |list| list.sort_by { |pr| [ pr.academy_first_day || Date.new(9999), pr.name ] } }
    end

    private

    def participation(rec, feedbacks)
      pa = rec.recordable
      paid = pa.paid_cents
      # Une session annulée n'attend rien (2026-10-21) : lu sur le bucket déjà
      # chargé, la même règle que `Participant#expected_cents`.
      owes = SeatCounts::ENROLLED_STATUSES.include?(pa.status) && !rec.bucket.academy_cancelled?
      due = owes ? [ pa.tariff_cents - paid, 0 ].max : 0
      [ pa.contact_id, Participation.new(project: rec.bucket, status: pa.status, paid_cents: paid, due_cents: due,
                                         feedbacks: feedbacks.fetch([ pa.contact_id, rec.bucket_id ], 0),
                                         recording: rec, payment_plan: pa.payment_plan) ]
    end

    # { [contact_id, project_id] => n } — les retours de séance signés.
    def feedback_counts(ids)
      SessionFeedback.where(contact_id: ids)
                     .joins("JOIN recordings r ON r.recordable_type = 'SessionFeedback' AND r.recordable_id = session_feedbacks.id")
                     .where(r: { status: "active", bucket_id: @projects.select(:id) })
                     .group(:contact_id, "r.bucket_id").count
    end
  end
end
