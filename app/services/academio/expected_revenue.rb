module Academio
  # RECETTE ATTENDUE d'une activité — ce que les inscriptions ENGAGENT, à distinguer de
  # l'ENCAISSÉ (les Payment `paid`, cf. FinancialReport).
  #
  # Deux sources, ADDITIVES (comme le legacy : `payment_amount = items + packs`) :
  #   • tarifs individuels = Σ, sur les participants INSCRITS (registered|confirmed),
  #     du prix de leur catégorie. Un inscrit sans catégorie compte pour 0 ; un
  #     inscrit dont la place est DANS UN PACK (`pack_seat`, #1076) compte pour 0
  #     aussi — sa catégorie n'est que l'étiquette du siège, le pack en porte le
  #     prix. Sans cette exclusion, un duo à 1 700 € gonflait l'attendu de 1 960 € ;
  #   • packs = Σ, sur les RegistrationPack de ces mêmes inscrits, de `price_cents × quantity`
  #     (prix figé à la sélection). Même filtre d'inscrits → aucun double compte ;
  #   • moins les RÉDUCTIONS des codes promo (`participants.discount_cents`, 2026-10-07),
  #     retirées côté tarifs individuels : la somme par activité reste celle des
  #     `Participant#expected_cents` (une réduction ne dépasse jamais le dû) ;
  #   • une activité ANNULÉE n'attend rien (2026-10-21) : zéro, comme
  #     `Participant#expected_cents`.
  #
  # Extrait du ReportingController (2026-07-14) : le calcul servait à un « Volet financier »
  # qui vivait dans le Reporting — un troisième tableau financier, en plus du Bilan. Il est
  # désormais la SOURCE UNIQUE de deux usages :
  #   • une COLONNE « Attendu » de l'écran Remplissage (le montant attendu EST le remplissage
  #     exprimé en euros : la même donnée, pas une section à part) ;
  #   • le « RESTE À ENCAISSER » du Bilan (attendu − encaissé) — qui n'a pas payé. C'est
  #     l'information la plus actionnable d'Academio, et elle n'existait sur aucun écran.
  class ExpectedRevenue
    ENROLLED_STATUSES = %w[registered confirmed].freeze

    def initialize(hub, activity_ids)
      @hub = hub
      @activity_ids = Array(activity_ids)
    end

    # { activity_id => cents attendus (individuel + packs) }
    def by_activity
      @by_activity ||= begin
        ind = individual_by_activity
        pk  = pack_by_activity
        @activity_ids.index_with { |id| ind[id].to_i + pk[id].to_i }
      end
    end

    def total_cents = by_activity.values.sum

    private

    def individual_by_activity
      return {} if @activity_ids.empty?
      Recording.active.not_in_cancelled_activity
               .where(recordable_type: "Participant", bucket_id: @activity_ids)
               .joins("JOIN participants p ON p.id = recordings.recordable_id")
               .where(p: { status: ENROLLED_STATUSES })
               .joins("LEFT JOIN participant_categories pc ON pc.id = p.participant_category_id")
               .group("recordings.bucket_id")
               .sum(Arel.sql("CASE WHEN p.pack_seat THEN 0 ELSE COALESCE(pc.price_cents, 0) END - p.discount_cents"))
    end

    def pack_by_activity
      return {} if @activity_ids.empty?
      RegistrationPack
        .joins("JOIN recordings pr ON pr.recordable_type = 'Participant' AND pr.recordable_id = registration_packs.participant_id AND pr.status = 'active'")
        .joins("JOIN participants p ON p.id = registration_packs.participant_id")
        .where(p: { status: ENROLLED_STATUSES })
        .where(pr: { bucket_id: @activity_ids })
        .where.not(pr: { bucket_id: Project.academy_cancelled.select(:id) })
        .group("pr.bucket_id")
        .sum(Arel.sql("registration_packs.price_cents * registration_packs.quantity"))
    end
  end
end
