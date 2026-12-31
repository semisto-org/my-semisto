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

      # Le dépôt d'un enregistrement : un plafond et des types, côté serveur (le
      # `accept` de l'écran n'est qu'un confort). Une réunion de plusieurs heures
      # tient dans 2 Go ; au-delà ou hors audio/vidéo, 422 nommé.
      AUDIO_MAX_OCTETS = 2.gigabytes
      AUDIO_TYPES = %r{\A(audio/|video/|application/ogg\z)}

      # Lire un transcript est ouvert à qui OUVRE l'événement (le même droit que la
      # page, lecteur non membre du projet compris) ; l'écrire, le relancer ou
      # nommer ses voix reste réservé à la spine (`visible_recordings`).
      LECTURES = %w[show attribution audio_file download].freeze

      def show
        transcript = entry.meeting_transcript
        return render_error("transcript_not_found", :not_found) if transcript.nil?

        render json: { transcript: serialize(transcript) }
      end

      # Le dépôt d'AUDIO, pour l'écran React (multipart, `audio`) : même méthode
      # de modèle que l'écran v1 (`deposer_audio!`), même job ensuite. Le serveur
      # ne refuse pas un dépôt parce que la chaîne n'est pas installée : c'est le
      # job qui le constate et pose l'état. 422 `audio_missing` sans fichier,
      # 409 `transcript_processing` pendant une transcription.
      def audio
        file = params[:audio]
        return render_error("audio_missing", :unprocessable_content) unless file.respond_to?(:original_filename)
        return render_error("audio_too_large", :unprocessable_content, max_bytes: AUDIO_MAX_OCTETS) if file.size > AUDIO_MAX_OCTETS
        return render_error("audio_type_invalid", :unprocessable_content) unless AUDIO_TYPES.match?(file.content_type.to_s)

        transcript = MeetingTranscript.deposer_audio!(entry: entry, by: Current.user, fichier: file)
        TranscriptionJob.perform_later(transcript.id)
        render json: { transcript: serialize(transcript.reload) }, status: :created
      end

      # L'enregistrement, pour l'écoute réplique par réplique : une URL de
      # service à durée de vie courte, derrière la même frontière que la page.
      def audio_file
        transcript = entry.meeting_transcript
        return render_error("transcript_not_found", :not_found) if transcript.nil?
        return render_error("no_audio", :not_found) unless transcript.audio.attached?

        ActiveStorage::Current.url_options = { protocol: request.protocol, host: request.host, port: request.optional_port }
        redirect_to transcript.audio.url(expires_in: 1.hour, disposition: "inline"), allow_other_host: true
      end

      # Le fichier tel qu'on le redéposerait ailleurs : la forme plate
      # `{speaker, text}`, avec les noms attribués.
      def download
        transcript = entry.meeting_transcript
        return render_error("transcript_not_found", :not_found) if transcript.nil?

        send_data JSON.pretty_generate(transcript.resolved_lines),
                  filename: "transcript-#{params[:recording_id]}.json", type: "application/json",
                  disposition: "attachment"
      end

      # Ce que l'écran « Attribuer les voix » lit en un appel : le transcript,
      # les personnes proposables (humains du hub qui portent l'événement, les
      # présents d'abord), les personnes sans compte déjà rencontrées, et pour
      # chaque voix plusieurs répliques parlantes. Les listes viennent du MODÈLE
      # telles quelles : l'écran ne décide de rien.
      def attribution
        transcript = entry.meeting_transcript
        return render_error("transcript_not_found", :not_found) if transcript.nil?

        seen = transcript.attended_candidate_ids
        render json: {
          attribution: {
            transcript: serialize(transcript),
            people: transcript.candidates.map { |u| { value: "user:#{u.id}", label: u.display_name, attended: seen.include?(u.id) } },
            contacts: transcript.contact_candidates.map { |c| { value: "contact:#{c.id}", label: c.display_name } },
            excerpts: transcript.speakers.to_h do |v|
              [ v.id, v.extraits.map { |x| { text: x["text"], start: x["start"], rank: x["rang"] } } ]
            end
          }
        }
      end

      # D8 — le dépôt d'un transcript déjà fait, au format plat `[{speaker,
      # text}]` (celui de MacWhisper). `lines` est le nom canonique ; une charge
      # utile qui est directement le tableau passe aussi.
      def create
        content = params[:lines].presence || params[:transcript].presence
        raise MeetingTranscript::InvalidPayload if content.blank?

        content = content.map { |l| l.respond_to?(:to_unsafe_h) ? l.to_unsafe_h : l } if content.is_a?(Array)
        transcript = MeetingTranscript.deposer_json!(entry: entry, by: Current.user, contenu: content)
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

        requests = attributions
        raise MeetingTranscript::InvalidPayload if requests.empty?

        requests.each do |id, designation|
          voice = transcript.speakers.find_by(id: id)
          return render_error("speaker_not_found", :not_found) if voice.nil?

          voice.attribuer!(designation)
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

        voice = transcript.speakers.find_by(id: params[:speaker_id])
        return render_error("speaker_not_found", :not_found) if voice.nil?

        name = params[:full_name].to_s.squish
        return render_error("name_missing", :unprocessable_content) if name.blank?

        contact = transcript.attribuer_contact!(voice, nom: name, email: params[:email])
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
        requests = params[:voices]
        return {} unless requests.respond_to?(:each_key)

        requests.each_key.to_h do |id|
          value = requests[id]
          raise MeetingTranscript::InvalidPayload unless value.nil? || value.is_a?(String) || value.is_a?(Integer)

          [ id, value ]
        end
      end

      def entry
        reach = LECTURES.include?(action_name) ? openable_recordings : visible_recordings
        @entry ||= reach.where(recordable_type: "ScheduleEntry").find(params[:recording_id]).recordable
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

      def serialize_speaker(voice)
        {
          id: voice.id, label: voice.label, voice_label: voice.voice_label,
          excerpt: voice.excerpt, user_id: voice.user_id,
          # #1110 (ISC-1021/1022) — la voix d'une personne SANS compte. Le nom se
          # lit dans `display_name`, qui tranche une fois entre l'utilisateur, le
          # contact et l'étiquette brute — un client n'apprend pas à distinguer.
          contact_id: voice.contact_id,
          display_name: voice.display_name,
          attributed: voice.attributed?,
          # L'empreinte elle-même ne sort JAMAIS : c'est de la biométrie scellée
          # au hub (D16). On expose le FAIT de la reconnaissance, pas le vecteur.
          has_embedding: voice.embedding.present?,
          recognized: voice.recognized, similarity: voice.similarity,
          confirmed_at: voice.confirmed_at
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
