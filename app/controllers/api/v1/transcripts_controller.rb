module Api
  module V1
    # T7 Réunions (ISC-816/824/825/822) — le transcript d'une réunion par
    # l'API : le LIRE, en DÉPOSER un déjà fait, ATTRIBUER ses voix — via le
    # recording de l'événement (patron AgendaItem/MeetingNote : l'annexe
    # s'expose par son parent, jamais en ressource parallèle).
    #
    # Le dépôt d'AUDIO n'est pas ici : un binaire de plusieurs centaines de
    # méga-octets ne se pousse pas dans une charge utile JSON, et le mandat
    # d'autonomie porte sur ce qui se pilote — déposer un transcript, le lire,
    # nommer les voix. C'est déclaré, pas oublié.
    #
    # Les refus sont NOMMÉS, jamais un fourre-tout : `invalid_transcript` (422)
    # pour une charge utile qui n'a pas la forme `{speaker, text}`,
    # `transcript_processing` (409) quand le pipeline a la main,
    # `speaker_not_found` (404) pour une voix qui n'est pas de ce transcript,
    # `not_a_participant` (422) pour une personne qui n'est pas un humain du hub.
    class TranscriptsController < BaseController
      before_action { require_scope!(:projecto) }
      # ISC-1261 (#1255) — 422 `not_a_meeting` hors mode réunion, en lecture
      # comme en écriture. Inclus APRÈS la garde de scope : on ne renseigne pas
      # la nature d'un événement à un jeton qui n'a pas le droit de le lire.
      include MeetingModeGuarded

      rescue_from MeetingTranscript::InvalidPayload, with: :invalid_transcript
      rescue_from MeetingTranscript::Processing, with: :transcript_processing
      rescue_from MeetingTranscriptSpeaker::NotAParticipant, with: :not_a_participant
      rescue_from MeetingTranscript::NoAudio, with: :no_audio

      def show
        transcript = entry.meeting_transcript
        return render_error("transcript_not_found", :not_found) if transcript.nil?

        render json: { transcript: serialize(transcript) }
      end

      # D8 — le dépôt d'un transcript déjà fait, au format plat `[{speaker,
      # text}]` (celui de MacWhisper). `lines` est le nom canonique ; une charge
      # utile qui est directement le tableau passe aussi.
      def create
        contenu = params[:lines].presence || params[:transcript].presence
        raise MeetingTranscript::InvalidPayload if contenu.blank?

        contenu = contenu.map { |l| l.respond_to?(:to_unsafe_h) ? l.to_unsafe_h : l } if contenu.is_a?(Array)
        transcript = MeetingTranscript.deposer_json!(entry: entry, by: Current.user, contenu: contenu)
        render json: { transcript: serialize(transcript) }, status: :created
      end

      # ISC-824/825 — attribuer les voix. `voices` : { "<speaker_id>" =>
      # <désignation ou null> }. Une attribution confirmée enrôle ou enrichit
      # l'empreinte du hub (D16) — la garde vit AU MODÈLE, l'API la traduit.
      #
      # #1110 — la désignation est « user:12 », « contact:7 », ou un entier nu
      # (un utilisateur, la forme d'avant, qui continue de passer). Un contact
      # d'un AUTRE hub, ou une organisation, ressort en 422 `not_a_participant` :
      # la porte est la même que celle de l'écran et de la console.
      def voices
        transcript = entry.meeting_transcript
        return render_error("transcript_not_found", :not_found) if transcript.nil?

        demandes = attributions
        raise MeetingTranscript::InvalidPayload if demandes.empty?

        demandes.each do |id, designation|
          voix = transcript.speakers.find_by(id: id)
          return render_error("speaker_not_found", :not_found) if voix.nil?

          voix.attribuer!(designation)
        end
        MeetingTranscript.diffuser(entry)
        render json: { transcript: serialize(transcript.reload) }
      end

      # Parité interface ↔ API (#1110, ISC-1023) — LA PERSONNE EXTÉRIEURE :
      # `speaker_id`, `full_name`, `email?`. Le contact est retrouvé ou créé dans
      # le hub du TRANSCRIPT, puis la voix lui est attribuée — même méthode que
      # l'écran (`MeetingTranscript#attribuer_contact!`). 404
      # `speaker_not_found`, 422 `name_missing`, 422 `invalid` (contact refusé).
      def contact
        transcript = entry.meeting_transcript
        return render_error("transcript_not_found", :not_found) if transcript.nil?

        voix = transcript.speakers.find_by(id: params[:speaker_id])
        return render_error("speaker_not_found", :not_found) if voix.nil?

        nom = params[:full_name].to_s.squish
        return render_error("name_missing", :unprocessable_content) if nom.blank?

        contact = transcript.attribuer_contact!(voix, nom: nom, email: params[:email])
        render json: { contact: { id: contact.id, display_name: contact.display_name },
                       transcript: serialize(transcript.reload) }
      end

      # Parité interface ↔ API — RELANCER la transcription serveur (après un
      # échec, ou quand la chaîne arrive enfin). Même méthode que l'écran
      # (`MeetingTranscript#relancer!`) : état remis « en attente », job en
      # file. 422 `no_audio` pour un transcript déposé sans enregistrement.
      def relance
        transcript = entry.meeting_transcript
        return render_error("transcript_not_found", :not_found) if transcript.nil?

        transcript.relancer!
        render json: { transcript: serialize(transcript.reload) }, status: :accepted
      end

      private

      # `voices` : { "<id de voix>" => "<id de personne ou null>" }. Les clés
      # sont des IDENTIFIANTS, pas un schéma : on lit clé par clé plutôt que de
      # « permit! » une forme qu'on ne peut pas énumérer, et tout ce qui n'est
      # pas un scalaire est un refus nommé.
      def attributions
        demandes = params[:voices]
        return {} unless demandes.respond_to?(:each_key)

        demandes.each_key.to_h do |id|
          valeur = demandes[id]
          raise MeetingTranscript::InvalidPayload unless valeur.nil? || valeur.is_a?(String) || valeur.is_a?(Integer)

          [ id, valeur ]
        end
      end

      def entry
        @entry ||= visible_recordings.where(recordable_type: "ScheduleEntry")
                                     .find(params[:recording_id]).recordable
      end

      def serialize(transcript)
        {
          id: transcript.id,
          status: transcript.status,
          source: transcript.source,
          duration_seconds: transcript.duration_seconds,
          processing_seconds: transcript.processing_seconds,
          error_code: transcript.error_code,
          # #1075 — le DÉTAIL de l'échec (sortie brute de ffmpeg / whisper /
          # sherpa-onnx), aux admins du hub seulement, comme à l'écran. Sans lui,
          # diagnostiquer une transcription ratée en prod demandait un accès à la
          # base — c'est exactement ce que le mandat d'autonomie API interdit.
          # `nil` pour les autres : la clé existe toujours, sa valeur est gardée.
          error_detail: (transcript.error_detail if admin_du_hub?),
          audio_attached: transcript.audio.attached?,
          voices_total: transcript.voices_total,
          voices_attributed: transcript.voices_attributed,
          speakers: transcript.speakers.map { |v| serialize_speaker(v) },
          lines: transcript.resolved_lines,
          created_at: transcript.created_at,
          updated_at: transcript.updated_at
        }
      end

      def serialize_speaker(voix)
        {
          id: voix.id, label: voix.label, voice_label: voix.voice_label,
          excerpt: voix.excerpt, user_id: voix.user_id,
          # #1110 (ISC-1021/1022) — la voix d'une personne SANS compte. Le nom se
          # lit dans `display_name`, qui tranche une fois entre l'utilisateur, le
          # contact et l'étiquette brute — un client n'apprend pas à distinguer.
          contact_id: voix.contact_id,
          display_name: voix.display_name,
          attributed: voix.attributed?,
          # L'empreinte elle-même ne sort JAMAIS : c'est de la biométrie scellée
          # au hub (D16). On expose le FAIT de la reconnaissance, pas le vecteur.
          has_embedding: voix.embedding.present?,
          recognized: voix.recognized, similarity: voix.similarity,
          confirmed_at: voix.confirmed_at
        }
      end

      # Le même critère que `require_api_admin!`, en LECTURE : on ne refuse pas la
      # requête, on tait un champ.
      def admin_du_hub?
        Current.user.memberships.find_by(hub_id: Current.hub&.id)&.admin?
      end

      def invalid_transcript = render_error("invalid_transcript", :unprocessable_content)
      def transcript_processing = render_error("transcript_processing", :conflict)
      def not_a_participant = render_error("not_a_participant", :unprocessable_content)
      def no_audio = render_error("no_audio", :unprocessable_content)
    end
  end
end
