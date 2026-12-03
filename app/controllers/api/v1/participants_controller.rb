module Api
  module V1
    # Parité — les gestes de la coordination sur UNE INSCRIPTION, jumeaux de
    # `ParticipantsController` : corriger l'inscription, créer le paiement du
    # solde, envoyer le lien de paiement, relancer l'acompte, renvoyer la
    # confirmation. Chacun APPELLE la méthode du modèle que l'écran appelle — le
    # journal des envois (`AcademyEmailDelivery`) et les e-mails sont donc les
    # mêmes, quelle que soit la porte.
    #
    # `:id` est l'id du RECORDING du participant. Rembourser n'est pas ici : c'est
    # `POST /payments/{id}/refund`, qui appelle déjà `Payment#refund!`.
    class ParticipantsController < TrainingToolController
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
