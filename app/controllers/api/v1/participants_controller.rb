module Api
  module V1
    # Parité — les gestes de la coordination sur UNE INSCRIPTION, jumeaux de
    # `ParticipantsController` : corriger l'inscription, créer le paiement du
    # solde, envoyer le lien de paiement, relancer l'acompte, renvoyer la
    # confirmation. Chacun APPELLE la méthode du modèle que l'écran appelle — le
    # journal des envois (`AcademyEmailDelivery`) et les e-mails sont donc les
    # mêmes, quelle que soit la porte.
    #
    # `:id` est l'id du RECORDING du participant. Rembourser se fait aussi par
    # `POST /payments/{id}/refund` ; `refund_payment` est le jumeau de la fiche v1,
    # qui cherche le paiement PAR l'inscription et confirme le montant.
    class ParticipantsController < TrainingToolController
      # L'argent ne part que depuis l'écran, et un email aux participant·es non plus : jamais un jeton Bearer.
      before_action :require_screen!, only: %i[refund_payment catch_up_messages]
      # Ni argent, ni lien de paiement, ni relance d'acompte « au nom de » quelqu'un : refusé en prise d'identité
      # (comme l'échéancier : `Participants::PaymentPlansController`, `Participants::PaymentInstallmentsController`).
      before_action :refuse_impersonation_for_payments!, only: %i[create_payment send_payment_link remind_deposit refund_payment]
      before_action { @recording = find_writable!("Participant", params[:id]) }

      # Les champs de `Participant::EDITABLE_ATTRIBUTES`. `participant_category_id`
      # (id du RECORDING du tarif, comme le formulaire) n'est touché que s'il est
      # envoyé — présent et vide, il détache le tarif.
      def update
        participant = @recording.recordable
        attrs = params.permit(*Participant::EDITABLE_ATTRIBUTES).to_h
        if params.key?(:participant_category_id)
          attrs[:participant_category] = if params[:participant_category_id].present?
            openable_recordings.where(recordable_type: "ParticipantCategory").find(params[:participant_category_id]).recordable
          end
        end
        participant.update!(attrs)
        render json: { participant: serialize_participant(@recording.reload) }
      end

      def create_payment
        payment = @recording.recordable.create_balance_payment!
        return render_error("nothing_due", :unprocessable_content) unless payment

        render json: { payment: serialize_payment(payment) }, status: :created
      rescue Participant::BalancePaymentRefused => e
        render_error(e.code.to_s, :unprocessable_content, message: e.message)
      end

      def send_payment_link
        payment = @recording.recordable.send_payment_link!
        return render_error("no_pending_payment", :unprocessable_content) unless payment

        render json: { payment: serialize_payment(payment), sent_to: @recording.recordable.contact.email }
      end

      def remind_deposit
        case @recording.recordable.remind_deposit!
        when :nothing_to_remind then render_error("nothing_to_remind", :unprocessable_content)
        when :already_today then render_error("deposit_reminder_already_today", :conflict)
        else render json: { sent_to: @recording.recordable.contact.email }
        end
      end

      def resend_confirmation
        return render_error("no_email", :unprocessable_content) unless @recording.recordable.resend_confirmation!

        render json: { sent_to: @recording.recordable.contact.email }
      end

      # Rembourser un paiement ENCAISSÉ de cette inscription, jumeau du geste de la
      # fiche v1 (`ParticipantsController#refund_payment`) : `Payment#refund!`, émis
      # chez Stripe quand le paiement y est passé, ou `manual=true` pour un
      # remboursement déjà fait depuis la banque. Toujours le montant ENTIER du
      # paiement, jamais plus : `amount_cents` est le montant que la personne a
      # confirmé à l'écran, et un paiement qui ne porte plus ce montant répond 409
      # `amount_changed` sans rien faire. Rejoué (double clic, coupure), un
      # paiement déjà remboursé répond 200 `already_refunded` sans second geste.
      def refund_payment
        participant = @recording.recordable
        payment = participant.payments.find(params.require(:payment_id))
        confirmed = params[:amount_cents].to_s.strip
        return render_error("amount_required", :unprocessable_content, field: "amount_cents") unless confirmed.match?(/\A\d+\z/)

        manual = ActiveModel::Type::Boolean.new.cast(params[:manual]) == true
        outcome = Payment.transaction do
          payment.lock!
          if payment.refunded? then :already
          elsif confirmed.to_i != payment.amount_cents then :amount_changed
          else payment.refund!(manual: manual) && :refunded
          end
        end
        return render_error("amount_changed", :conflict, amount_cents: payment.amount_cents) if outcome == :amount_changed

        render json: {
          payment: AcademyRegistrationResource.payment(payment.reload),
          already_refunded: outcome == :already,
          money: { expected_cents: participant.expected_cents, paid_cents: participant.paid_cents }
        }
      rescue Payment::NotRefundable => e
        render_error("not_refundable", :unprocessable_content, message: e.message)
      end

      # 2026-10-24 — le RATTRAPAGE : renvoie à cette personne, à elle seule, les
      # emails écrits aux participant·es envoyés avant son inscription
      # (`Academio::TrainingMessages.catch_up!`). `dismiss=true` les écarte.
      def catch_up_messages
        participant = @recording.recordable
        activity = @recording.bucket
        return render_error("not_academy", :unprocessable_content) unless activity&.academy?

        if ActiveModel::Type::Boolean.new.cast(params[:dismiss])
          ::Academio::TrainingMessages.dismiss_catch_up!(activity, participant)
          return render json: { sent_count: 0, dismissed: true }
        end
        render json: { sent_count: ::Academio::TrainingMessages.catch_up!(activity, participant) }
      rescue GmailAcademy::Error, Net::SMTPError, IOError, SystemCallError => e
        # Comme l'écran v1 : l'échec se dit, et ne se perd pas. Le détail technique
        # reste au journal ; la réponse dit seulement que rien n'est parti.
        Rails.error.report(e, handled: true)
        render_error("send_failed", :bad_gateway, message: I18n.t("training_messages.catch_up.failed_generic"))
      end
    end
  end
end
