module Api
  module V1
    module Uploads
      # Docs & Files (ISC-1302, #1259) — LA TRANSCRIPTION D'UN FICHIER, par
      # l'API. Deux gestes seulement, parce qu'il n'y en a pas d'autre : LANCER
      # et LIRE L'ÉTAT.
      #
      # Ce contrôleur ne décide de rien. Les trois refus qu'il rend viennent
      # tous d'ailleurs, et c'est ce qui garantit qu'ils sont les mêmes qu'à
      # l'écran et qu'en console :
      #   • 409 `transcript_processing` — `UploadTranscription.lancer!` refuse un
      #     double enfilage (D4 autorise une SECONDE transcription, jamais deux
      #     EN VOL) ;
      #   • 422 `not_transcribable` — le fichier n'a pas de piste sonore ;
      #   • 403 `read_only_project` — `ProjectWriteGuarded`, au modèle, pour qui
      #     n'est pas membre du projet (`BaseController` le traduit).
      #
      # `:upload_id` est l'identifiant du RECORDING du fichier, comme partout
      # dans cette API.
      class TranscriptsController < BaseController
        before_action { require_scope!(:projecto) }

        rescue_from UploadTranscription::Processing, with: :transcript_processing
        rescue_from UploadTranscription::NotTranscribable, with: :not_transcribable

        def show
          transcription = upload.transcriptions.first
          return render_error("transcript_not_found", :not_found) if transcription.nil?

          render json: { transcript: serialize(transcription), documents: documents_prets }
        end

        def create
          transcription = UploadTranscription.lancer!(upload: upload, by: Current.user)
          UploadTranscriptionJob.perform_later(transcription.id)
          render json: { transcript: serialize(transcription) }, status: :created
        end

        # ISC-1299 — RELANCER après un échec : la MÊME transcription repart
        # (`UploadTranscription#relancer!`), son travail par tranches est
        # conservé et le pipeline reprend à la première tranche manquante. C'est
        # le bouton « Relancer » de l'écran ; « Retranscrire » (une NOUVELLE
        # transcription) reste `POST …/transcript`. Mêmes refus : 409 si elle
        # tourne encore, 403 `read_only_project` pour qui n'est pas membre, et
        # 404 `transcript_not_found` s'il n'y a rien à relancer.
        def relance
          transcription = upload.transcriptions.first
          return render_error("transcript_not_found", :not_found) if transcription.nil?

          UploadTranscriptionJob.perform_later(transcription.relancer!.id)
          render json: { transcript: serialize(transcription) }
        end

        private

        # `openable_recordings` et non `visible_recordings` : depuis #1170, tout
        # projet du hub est LISIBLE, et c'est la garde d'écriture du modèle qui
        # refuse. Chercher dans le scope restreint aurait rendu 404 là où la
        # doctrine exige 403 — « le projet existe pour ce porteur de jeton, un
        # 404 serait un mensonge sur ce qu'il vient de lire ». L'isolation HUB,
        # elle, ne bouge pas : un fichier d'un autre hub reste introuvable.
        def upload
          @upload ||= openable_recordings.where(recordable_type: "Upload")
                                         .find(params[:upload_id]).recordable
        end

        # D4 : un fichier peut porter plusieurs transcriptions ; celles qui ont
        # produit un document se listent, la plus récente en premier (v1
        # `uploads/transcripts/_stream`).
        def documents_prets
          upload.transcriptions.select { |t| t.ready? && t.document&.recording }
                .map { |t| { id: t.id, document_recording_id: t.document.recording.id, created_at: t.created_at } }
        end

        def serialize(transcription)
          {
            id: transcription.id,
            status: transcription.status,
            error_code: transcription.error_code,
            # Le détail technique (sortie brute de ffmpeg / whisper /
            # sherpa-onnx) est réservé aux admins du hub, comme pour les
            # réunions : c'est une information de serveur. La clé existe
            # toujours, sa valeur est gardée.
            error_detail: (transcription.error_detail if admin_du_hub?),
            # La phrase de l'écran pour un échec (le détail technique, lui, reste
            # réservé aux admins), et depuis quand une transcription tourne.
            failure_message: (I18n.t(transcription.failure_key) if transcription.failed?),
            processing_elapsed_seconds: transcription.processing_elapsed_seconds,
            duration_seconds: transcription.duration_seconds,
            processing_seconds: transcription.processing_seconds,
            slices_done: transcription.slices_done_count,
            slices_total: transcription.slices_total,
            # Les DEUX identifiants du document produit, et c'est délibéré : le
            # premier est celui du recordable, le second celui de la spine —
            # c'est lui qu'on redonne à `/api/v1/recordings/{id}`. En exposer un
            # seul obligerait le client à deviner lequel.
            document_id: transcription.document_id,
            document_recording_id: transcription.document&.recording&.id,
            voices_total: transcription.voix_ordonnees.size,
            lines: transcription.lines,
            created_at: transcription.created_at,
            updated_at: transcription.updated_at
          }
        end

        def admin_du_hub?
          Current.user.memberships.find_by(hub_id: Current.hub&.id)&.admin?
        end

        def transcript_processing = render_error("transcript_processing", :conflict)
        def not_transcribable = render_error("not_transcribable", :unprocessable_content)
      end
    end
  end
end
