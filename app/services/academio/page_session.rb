module Academio
  # v2 : la page d'une session, onglet « Inscrit·es » (`GET /api/v1/my/academy/sessions/:id`),
  # pour l'écran React `/app/academy/sessions/:id`.
  #
  # Les MÊMES lectures que l'écran v1 (`ParticipantListsController#show`) :
  #   • l'en-tête partagé de la session (`Academio::SessionHeader`) : parcours,
  #     dates, lieu, animateur·rices, jauges, chiffres des onglets ;
  #   • les inscriptions groupées comme la v1 : le vivant (confirmées puis
  #     inscrites), « À traiter » (rien reçu depuis un mois), la liste d'attente,
  #     les annulées ;
  #   • le bandeau d'argent : encaissé, attendu, reste en deux populations ;
  #   • les places (`SeatCounts`, #1077), le prix de base et ses packs, le lien
  #     d'inscription publique et ce qui partira tout seul.
  # Lecture seule : rien n'est écrit, sauf le jeton d'inscription que la v1 pose
  # aussi à la demande quand les inscriptions sont ouvertes.
  class PageSession
    attr_reader :list, :activity, :header

    def initialize(list)
      @list = list
      @activity = list.bucket
      @header = SessionHeader.new(list)
    end

    def categories
      @categories ||= list.children.where(recordable_type: "ParticipantCategory").active.order(:created_at).includes(:recordable).to_a
    end

    def recs
      @recs ||= list.children.where(recordable_type: "Participant").active
                    .includes(recordable: [ :contact, :participant_category, :payments, :promo_code,
                                            { companion_of_participant: :contact },
                                            { payment_plan: { payment_installments: %i[payment academy_email_deliveries] }, registration_packs: :training_pack } ])
                    .order(:created_at).to_a
    end

    def groups = @groups ||= recs.group_by { |r| r.recordable.status }

    # Le vivant : confirmées puis inscrites, comme la v1 ; « À traiter » en sort.
    def live = @live ||= groups.fetch("confirmed", []) + groups.fetch("registered", [])
    def to_process = @to_process ||= live.select { |r| r.recordable.stale_deposit? }
    def registrations = live - to_process
    def waiting_list = groups.fetch("waitlist", [])
    def canceled = groups.fetch("cancelled", [])

    def counted = @counted ||= live.map(&:recordable)
    def expected_cents = counted.sum(&:expected_cents)
    def collected_cents = counted.sum(&:paid_cents)

    # #1076 : le reste en deux populations, l'acompte reçu et le rien reçu.
    def remaining = @remainder ||= counted.select { |pa| pa.expected_cents > pa.paid_cents }
    def partial_remainder = remaining.count { |pa| pa.paid_cents.positive? }
    def remainder_without_payment = remaining.size - partial_remainder

    def places = @places ||= SeatCounts.from(counted)

    # La capacité de la page v1 : places déclarées, sinon somme des quotas.
    def capacity
      quota = categories.sum { |c| c.recordable.quota.to_i }
      declared_seats = activity.max_participants.to_i
      return declared_seats if declared_seats.positive?

      quota.positive? ? quota : nil
    end

    # Le tarif ne se lit sur la ligne que s'il distingue quelqu'un.
    def multiple_rates? = recs.map { |r| r.recordable.participant_category_id }.compact.uniq.size > 1

    def packs
      @packs ||= list.children.where(recordable_type: "TrainingPack").active.count
    end

    def registration_list
      @registration_list ||= list.recordable.tap do |rl|
        rl.ensure_registration_token! if rl.registration_open?
      end
    end
  end
end
