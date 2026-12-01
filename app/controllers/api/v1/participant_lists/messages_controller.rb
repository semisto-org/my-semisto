module Api
  module V1
    module ParticipantLists
      # Parité (2026-10-24) — LES EMAILS ÉCRITS AUX PARTICIPANT·ES d'une session,
      # jumeau de `::ParticipantLists::MessagesController` : même composition
      # (`Academio::TrainingMessages.compose!`), même envoi (Gmail de formations@,
      # sinon l'app avec formations@ en copie), même rattrapage.
      #
      # `participant_ids` sont des ids de RECORDING de participant (comme le reste
      # de l'outil) ; absent, l'email part à toutes les inscriptions vivantes.
      # `files` : des `signed_id` de `/direct_uploads`. `document_ids` : des ids
      # de recording de documents de CETTE session.
      class MessagesController < TrainingToolController
        def index
          list = find_readable!
          activity = list.bucket
          messages = activity.training_messages.recent_first.includes(:author, :recipients)
          missed = ::Academio::TrainingMessages.missed_by(activity)
          render json: {
            messages: messages.map { |m| summary(m) },
            catch_ups: missed.map do |participant, msgs|
              { participant_recording_id: participant.recording&.id, name: participant.contact&.display_name,
                missed_message_ids: msgs.map(&:id) }
            end
          }
        end

        def show
          list = find_readable!
          message = list.bucket.training_messages.includes(recipients: { participant: [ :contact, :recording ] }).find(params[:id])
          render json: { message: detail(message) }
        end

        def create
          list = find_list!(params[:participant_list_id], academy_only: true)
          activity = list.bucket
          message = ::Academio::TrainingMessages.compose!(
            project: activity, author: Current.user,
            attributes: { subject: params[:subject], body: params[:body],
                          recipients_mode: params[:recipients_mode].presence || "bcc",
                          source_message_id: TrainingMessage.reusable_for(activity).find_by(id: params[:source_message_id])&.id },
            participant_ids: participant_ids(activity),
            cc_facilitators: ActiveModel::Type::Boolean.new.cast(params.fetch(:cc_facilitators, true)),
            files: Array(params[:files]).compact_blank + document_blobs(activity)
          )
          return render_error("invalid", :unprocessable_content, messages: message.errors.full_messages) unless message.persisted?

          render json: { message: detail(message) }, status: :created
        end

        def retry
          list = find_list!(params[:participant_list_id], academy_only: true)
          message = list.bucket.training_messages.find(params[:id])
          return render_error("not_failed", :unprocessable_content) unless message.failed?

          message.update!(status: "sending", error: nil)
          TrainingMessageDeliveryJob.perform_later(message.id)
          render json: { message: summary(message) }
        end

        private

        def find_readable!
          list = openable_recordings.where(recordable_type: "ParticipantList").find(params[:participant_list_id])
          raise ActiveRecord::RecordNotFound unless list.bucket.academy?

          list
        end

        def participant_ids(activity)
          live = ::Academio::TrainingMessages.recipients_for(activity)
          return live.map { |c| c.participant.id } unless params.key?(:participant_ids)

          wanted = Array(params[:participant_ids]).map(&:to_i)
          live.select { |c| wanted.include?(c.recording.id) }.map { |c| c.participant.id }
        end

        def document_blobs(activity)
          wanted = Array(params[:document_ids]).map(&:to_i)
          return [] if wanted.empty?

          TrainingDocuments.for(activity).select { |d| wanted.include?(d.recording&.id) && d.file.attached? }.map { |d| d.file.blob }
        end

        def summary(message)
          {
            id: message.id, subject: message.subject, status: message.status, channel: message.channel,
            recipients_mode: message.recipients_mode, cc: message.cc_addresses,
            recipients_count: message.recipients.count { |r| !r.excluded },
            author: message.author&.full_name, sent_at: message.sent_at, created_at: message.created_at,
            source_message_id: message.source_message_id, error: message.error
          }
        end

        def detail(message)
          summary(message).merge(
            body: message.body.to_s, body_text: message.body.to_plain_text,
            files: message.files.map { |f| { filename: f.filename.to_s, byte_size: f.byte_size, content_type: f.content_type } },
            recipients: message.recipients.map do |r|
              { participant_recording_id: r.participant.recording&.id, name: r.participant.contact&.display_name,
                email: r.email, excluded: r.excluded, catch_up: r.catch_up, sent_at: r.sent_at }
            end
          )
        end
      end
    end
  end
end
