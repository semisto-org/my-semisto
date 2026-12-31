module ParticipantLists
  # 2026-10-24 — ÉCRIRE AUX PARTICIPANT·ES d'une session, depuis l'onglet
  # « Emails » de la formation (demande de Michael : infos pratiques & co).
  #
  #   new    → le formulaire : destinataires (inscriptions vivantes, cochées),
  #            adresses visibles ou Cci, animateur·rices en Cc, pièces jointes
  #            (fichiers ou documents de la session), et « Repartir d'un email »
  #            envoyé pour une autre session de la même activité ;
  #   create → enregistre et met l'envoi en file (`TrainingMessageDeliveryJob`) ;
  #   show   → le message tel qu'il est parti, ses destinataires, son canal ;
  #   retry  → relance un envoi en échec.
  #
  # Même porte que les autres sous-pages de l'outil : la visibilité du recording
  # (appartenance au projet), aucun grant — et l'écriture refusée au lecteur seul.
  class MessagesController < ApplicationController
    include VersEcranReact

    before_action :require_hub
    before_action :load_list
    before_action :ensure_writable!, only: %i[new create retry]

    rate_limit to: 20, within: 1.hour, only: :create,
      with: -> { redirect_to participant_list_emails_path(params[:participant_list_id]), alert: t("training_messages.too_many") }

    def new
      vers_ecran_react(@list, "messages/new", garder: %i[from])
    end

    def create
      attrs = params.fetch(:training_message, {}).permit(:subject, :body, :recipients_mode, :source_message_id)
      attrs[:source_message_id] = reusable.find_by(id: attrs[:source_message_id])&.id
      files = Array(params.dig(:training_message, :files)).compact_blank +
              allowed_document_blobs(params.dig(:training_message, :document_ids)) +
              carried_blobs(params.dig(:training_message, :carried_files))
      @message = Academio::TrainingMessages.compose!(
        project: @activity, author: Current.user, attributes: attrs.to_h.symbolize_keys,
        participant_ids: params.dig(:training_message, :participant_ids),
        cc_facilitators: params.dig(:training_message, :cc_facilitators) == "1", files: files
      )
      if @message.persisted?
        redirect_to participant_list_message_path(@list, @message), notice: t("training_messages.queued")
      else
        redirect_to helpers.academy_session_v2_path(@list, "messages/new"), alert: @message.errors.full_messages.to_sentence
      end
    end

    def show
      message = @activity.training_messages.find(params[:id])
      redirect_to helpers.academy_session_v2_path(@list, "messages/#{message.id}")
    end

    def retry
      message = @activity.training_messages.find(params[:id])
      # Une seule écriture conditionnelle : deux relances simultanées n'en mettent qu'une en file.
      follow_up = TrainingMessage.where(id: message.id, status: "failed").update_all(status: "sending", error: nil, updated_at: Time.current)
      TrainingMessageDeliveryJob.perform_later(message.id) if follow_up == 1
      redirect_to participant_list_message_path(@list, message), notice: t("training_messages.queued")
    end

    private

    def load_list
      @list = visible_recording!("ParticipantList", params[:participant_list_id])
      @activity = @list.bucket
      raise ActiveRecord::RecordNotFound unless @activity.academy?
    end

    def ensure_writable!
      raise Project::ReadOnlyAccess, @activity unless @activity.writable_by?(Current.user)
    end

    def reusable = TrainingMessage.reusable_for(@activity)

    def allowed_document_blobs(ids)
      wanted = Array(ids).map(&:to_i)
      return [] if wanted.empty?

      TrainingDocuments.for(@activity).select { |d| wanted.include?(d.id) && d.file.attached? }.map { |d| d.file.blob }
    end

    # Les pièces jointes d'un email d'où l'on repart : seulement celles d'un
    # message que cet écran a le droit de proposer.
    def carried_blobs(ids)
      wanted = Array(ids).map(&:to_i)
      return [] if wanted.empty?

      ActiveStorage::Attachment.where(record_type: "TrainingMessage", name: "files", blob_id: wanted,
                                      record_id: reusable.select(:id)).includes(:blob).map(&:blob).uniq
    end
  end
end
