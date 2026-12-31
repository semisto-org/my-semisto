module Experience
  # Semisto Experience (2026-10-08) — L'ANNULATION D'UNE SESSION.
  #
  # Convention v2, article 7 (2026-10-12) : l'annulation n'est plus
  # automatique. Sous le minimum, la coordination est alertée
  # (Experience::MinAlert) et décide, après échange avec le formateur ; c'est
  # elle qui déclenche ce geste depuis la page de la date (ou par l'API). La
  # session passe « annulée » (le formulaire d'inscription se ferme), chaque
  # inscription est annulée, chaque paiement Stripe encaissé est remboursé en
  # entier (frais Stripe à charge de Semisto). Un paiement reçu hors Stripe ne
  # peut pas repartir d'ici : il est listé pour la coordination.
  #
  # Tout le monde est prévenu : les inscrits, le formateur (ses frais engagés
  # lui restent remboursés) et la coordination (bilan des remboursements).
  class Cancellation
    Result = Struct.new(:refunded, :manual, :failed, keyword_init: true) do
      def self.empty = new(refunded: [], manual: [], failed: [])
    end

    attr_reader :proposal, :result

    def initialize(proposal)
      @proposal = proposal
      @result = Result.empty
    end

    def call
      activity = proposal.project
      participants = live_participants(activity)
      ActiveRecord::Base.transaction do
        proposal.update!(cancelled_at: Time.current)
        activity.update!(academy_status: "cancelled")
        participants.each { |p| p.update!(status: "cancelled") }
      end

      participants.each { |participant| refund(participant) }
      participants.each { |participant| ExperienceMailer.cancelled_participant(participant, activity).deliver_later }
      ExperienceMailer.cancelled_trainer(proposal).deliver_later
      ExperienceMailer.cancelled_summary(proposal, summary).deliver_later
      result
    end

    private

    # Toutes les inscriptions vivantes, liste d'attente comprise : elles
    # tombent avec la session.
    def live_participants(activity)
      Recording.active.where(recordable_type: "Participant", bucket_id: activity.id)
               .preload(recordable: [ :contact, :payments ]).map(&:recordable)
               .select(&:alive?)
    end

    def refund(participant)
      participant.payments.select(&:paid?).each do |payment|
        if payment.stripe?
          payment.refund!
          result.refunded << payment
        else
          result.manual << payment
        end
      rescue Payment::NotRefundable => e
        Rails.logger.error("[Experience] remboursement du paiement ##{payment.id} impossible : #{e.message}")
        result.failed << payment
      end
    end

    # Ce que la coordination doit lire : qui a été remboursé, qui reste à
    # rembourser à la main (et pourquoi). Des valeurs simples, pour le job.
    def summary
      line = ->(payment) { { name: payment.participant&.contact&.civil_name.to_s, amount_cents: payment.amount_cents.to_i } }
      { refunded: result.refunded.map(&line), manual: result.manual.map(&line), failed: result.failed.map(&line) }
    end
  end
end
