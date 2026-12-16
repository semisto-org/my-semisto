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

    def groupes = @groupes ||= recs.group_by { |r| r.recordable.status }

    # Le vivant : confirmées puis inscrites, comme la v1 ; « À traiter » en sort.
    def vivantes = @vivantes ||= groupes.fetch("confirmed", []) + groupes.fetch("registered", [])
    def a_traiter = @a_traiter ||= vivantes.select { |r| r.recordable.stale_deposit? }
    def inscriptions = vivantes - a_traiter
    def liste_attente = groupes.fetch("waitlist", [])
    def annulees = groupes.fetch("cancelled", [])

    def comptees = @comptees ||= vivantes.map(&:recordable)
    def attendu_cents = comptees.sum(&:expected_cents)
    def encaisse_cents = comptees.sum(&:paid_cents)

    # #1076 : le reste en deux populations, l'acompte reçu et le rien reçu.
    def reste = @reste ||= comptees.select { |pa| pa.expected_cents > pa.paid_cents }
    def reste_partiel = reste.count { |pa| pa.paid_cents.positive? }
    def reste_sans_paiement = reste.size - reste_partiel

    def places = @places ||= SeatCounts.from(comptees)

    # La capacité de la page v1 : places déclarées, sinon somme des quotas.
    def capacite
      quota = categories.sum { |c| c.recordable.quota.to_i }
      places_declarees = activity.max_participants.to_i
      return places_declarees if places_declarees.positive?

      quota.positive? ? quota : nil
    end

    # Le tarif ne se lit sur la ligne que s'il distingue quelqu'un.
    def tarifs_multiples? = recs.map { |r| r.recordable.participant_category_id }.compact.uniq.size > 1

    def packs
      @packs ||= list.children.where(recordable_type: "TrainingPack").active.count
    end

    def liste_inscription
      @liste_inscription ||= list.recordable.tap do |rl|
        rl.ensure_registration_token! if rl.registration_open?
      end
    end
  end
end
