module Api
  module V1
    # ISC-437 — paiements et échéanciers : répondre « qui n'a pas soldé » sans
    # ouvrir un écran, enregistrer un encaissement depuis un script. Le hub-scope
    # passe par le RECORDING du participant (un participant vit dans un projet du
    # hub) ; marquer payé APPELLE Payment#mark_paid! — le même geste que le
    # webhook Stripe, jamais un statut écrit à la main.
    #
    # Accès (2026-10-05) : jeton `projecto`, et seulement les participants des
    # projets qu'on peut ouvrir et modifier (`accessible_projects`) — l'écran
    # passe par l'inscription visible, jamais par « tout le hub ».
    class PaymentsController < BaseController
      before_action { require_scope!(:projecto) }
      # L'argent ne part que depuis l'écran : jamais un jeton Bearer.
      before_action :require_screen!, only: :refund
      # Encaisser, marquer payé, annuler un lien, rembourser : jamais « au nom de » quelqu'un (prise d'identité : 403).
      before_action :refuse_impersonation_for_payments!, only: %i[create mark_paid cancel refund]

      def index
        scope = hub_payments.order(created_at: :desc)
        scope = scope.where(status: params[:status]) if params[:status].present?
        scope = scope.where(participant_id: params[:participant_id]) if params[:participant_id].present?
        payments = scope.offset(params[:offset].to_i).limit(100).includes(participant: { recording: :bucket })
        render json: { payments: payments.map { |p| serialize(p) } }
      end

      def show
        render json: { payment: serialize(find_payment) }
      end

      def create
        participant = hub_participants.find(params.require(:participant_id))
        # `status: "paid"` enregistre un encaissement déjà reçu, en UN geste,
        # comme le formulaire « Encaisser » de la v1 (`PaymentsController#create`) :
        # pas de paiement en attente laissé derrière si le second appel échouait.
        # La transition passe par `mark_paid!`, comme le webhook Stripe.
        received = params[:status].to_s == "paid"
        return render_error("invalid_status", :unprocessable_content) unless params[:status].blank? || %w[pending paid].include?(params[:status].to_s)
        # How the money came in, for a payment already received only.
        method = params[:payment_method].presence
        return render_error("invalid_payment_method", :unprocessable_content) if method && !(received && Payment::ENTRY_METHODS.include?(method))

        # Un paiement « en attente » est un lien de paiement de plus : la garde
        # du solde (`Participant#balance_payment_blocker`) vaut ici aussi, SOUS
        # le verrou du participant, comme `create_balance_payment!` : deux appels
        # simultanés se suivent, le second voit le lien du premier.
        payment = participant.with_lock do
          participant.payments.reset
          if !received && (blocker = participant.balance_payment_blocker)
            next render_error(blocker.to_s, :unprocessable_content, message: I18n.t("academio.payments.errors.#{blocker}"))
          end

          Payment.create!(
            participant: participant,
            kind: params[:kind].presence || "full",
            amount_cents: params.require(:amount_cents),
            reference: params[:reference],
            status: "pending"
          ).tap { |p| p.mark_paid!(payment_method: method) if received }
        end
        return if performed?

        render json: { payment: serialize(payment.reload) }, status: :created
      end

      def mark_paid
        payment = find_payment
        # Un lien annulé ne se marque pas payé à la main : l'encaissement qui l'a
        # remplacé est déjà compté. Seul le webhook Stripe l'encaisse encore, si un
        # virement arrive malgré tout (l'argent reçu ne se perd jamais).
        # Relu sous verrou par `mark_paid!(by_hand: true)` : une annulation au
        # même instant ne se fait pas réécrire en encaissement.
        payment.mark_paid!(by_hand: true)
        render json: { payment: serialize(payment.reload) }
      rescue Payment::CancelledPayment
        render_error("cancelled_payment", :unprocessable_content, message: I18n.t("academio.payments.errors.cancelled_payment"))
      end

      # Annuler un lien de paiement encore ouvert (`Payment#cancel!`) : sa page
      # publique et Stripe Checkout le refusent ensuite. Un refus dit pourquoi.
      def cancel
        payment = find_payment
        payment.cancel!
        render json: { payment: serialize(payment.reload) }
      rescue Payment::NotCancellable => e
        render_error(e.code.to_s, :unprocessable_content, message: e.message)
      end

      # Rembourser — le geste du modèle (`Payment#refund!`) : émis chez Stripe quand le
      # paiement y est passé, ou `manual=true` pour enregistrer un remboursement fait
      # depuis la banque. Un paiement qui ne se rembourse pas répond 422 et dit pourquoi.
      def refund
        payment = find_payment
        payment.refund!(manual: ActiveModel::Type::Boolean.new.cast(params[:manual]) == true)
        render json: { payment: serialize(payment.reload) }
      rescue Payment::NotRefundable => e
        render_error("not_refundable", :unprocessable_content, message: e.message)
      end

      # ISC-437 — les échéanciers : le plan d'un participant et ses échéances,
      # avec le découvert calculé par le modèle.
      def plans
        scope = PaymentPlan.where(participant_id: hub_participants.select(:id))
        scope = scope.where(participant_id: params[:participant_id]) if params[:participant_id].present?
        render json: {
          plans: scope.includes(:participant, payment_installments: :payment).map(&:api_payload)
        }
      end

      # « Qui n'a pas soldé » — le solde par participant d'une liste/activité.
      def outstanding
        participants = hub_participants
        participants = participants.where(id: Participant.where(id: participant_ids_of(params[:participant_list_id]))) if params[:participant_list_id].present?
        rows = participants.includes(:payments, recording: :bucket).filter_map { |participant|
          expected = participant.expected_cents
          paid = participant.paid_cents
          next if expected <= paid
          {
            participant_id: participant.id,
            contact_id: participant.contact_id,
            project: participant.recording&.bucket&.name,
            expected_cents: expected,
            paid_cents: paid,
            outstanding_cents: expected - paid
          }
        }
        render json: { outstanding: rows, total_outstanding_cents: rows.sum { |r| r[:outstanding_cents] } }
      end

      private

      def hub_participants
        Participant.joins(:recording).where(recordings: { bucket_id: accessible_projects.select(:id) })
      end

      def hub_payments
        Payment.where(participant_id: hub_participants.select(:id))
      end

      def participant_ids_of(list_recording_id)
        Recording.where(parent_id: list_recording_id, recordable_type: "Participant").select(:recordable_id)
      end

      def find_payment = hub_payments.find(params[:id])

      def serialize(payment)
        participant = payment.participant
        {
          id: payment.id, kind: payment.kind, status: payment.status,
          amount_cents: payment.amount_cents, reference: payment.reference,
          payment_method: payment.payment_method,
          paid_at: payment.paid_at, participant_id: payment.participant_id,
          # Ce qui dit si un remboursement peut partir d'ici, et ce qu'il est devenu.
          stripe_payment_intent_id: payment.stripe_payment_intent_id,
          refunded_at: payment.refunded_at, stripe_refund_id: payment.stripe_refund_id,
          contact_id: participant&.contact_id,
          project: participant&.recording&.bucket&.name,
          created_at: payment.created_at
        }
      end
    end
  end
end
