module ScheduleEntries
  # T7 Réunions (ISC-816/824/825, #997) — le transcript d'une réunion : dépôt de
  # l'audio, dépôt d'un JSON déjà fait, lecture en modale, attribution des voix.
  #
  # Aucune garde organisateurs (D8, même régime que le relevé d'actions) :
  # quiconque VOIT l'événement dépose et attribue — la frontière d'accès est
  # `visible_recording!`, la même que la page. Les gardes réelles vivent AU
  # MODÈLE : « à qui peut-on attribuer une voix » (humain du hub, #876) et « un
  # dépôt n'écrase pas un pipeline en cours ». Ce contrôleur les TRADUIT.
  #
  # D14 — on ne quitte jamais la page : la modale de LECTURE du transcript est
  # une frame chargée paresseusement, par utilisateur, jamais diffusée.
  # L'ATTRIBUTION, elle, a sa page depuis #1109 : D14 protège les gestes brefs,
  # et attribuer les voix d'une réunion d'une heure et demie n'en est pas un.
  class TranscriptsController < ApplicationController
    before_action :require_hub
    before_action :set_entry
    before_action :set_transcript,
                  only: [ :show, :voices, :update_voices, :audio_file, :create_contact, :relance, :download ]

    rescue_from MeetingTranscript::InvalidPayload, with: :charge_invalide
    rescue_from MeetingTranscript::Processing, with: :pipeline_occupe
    rescue_from MeetingTranscriptSpeaker::NotAParticipant, with: :pas_un_participant
    # ISC-1260 (#1255) — hors mode réunion, il n'y a pas de transcript à déposer.
    # La section a disparu de la fiche ; ceci attrape le POST forgé.
    rescue_from ScheduleEntry::NotAMeeting, with: :pas_une_reunion

    # Le dépôt d'AUDIO (ISC-816) : la fiche naît, le job serveur prend la suite.
    # Si la chaîne n'est pas installée, c'est le JOB qui le constatera et posera
    # l'état — pas ce contrôleur : on ne refuse pas un dépôt parce que la
    # machine n'est pas prête, on garde le fichier et on le dit.
    def audio
      fichier = params[:audio]
      return renvoyer(alert: t("meeting_transcript.erreur_audio_manquant")) if fichier.blank?

      transcript = MeetingTranscript.deposer_audio!(entry: @entry, by: Current.user, fichier: fichier)
      TranscriptionJob.perform_later(transcript.id)
      renvoyer(notice: t("meeting_transcript.flash_audio_depose"))
    end

    # Le dépôt d'un transcript DÉJÀ fait (D8) — fichier .json ou texte collé.
    # Ce chemin ne dépend de RIEN : il marche identiquement quand la chaîne
    # serveur est absente.
    def create
      contenu = params[:transcript_file].presence || params[:transcript_json].presence
      return renvoyer(alert: t("meeting_transcript.erreur_json_manquant")) if contenu.blank?

      MeetingTranscript.deposer_json!(entry: @entry, by: Current.user, contenu: contenu)
      renvoyer(notice: t("meeting_transcript.flash_transcript_depose"))
    end

    # La modale de LECTURE (ISC-824) — réplique par réplique, voix nommées.
    def show
      @lines = @transcript.resolved_lines
    end

    # L'ÉCRAN d'ATTRIBUTION (#1109, ISC-1015) — une PAGE, plus une modale.
    #
    # Michael, le 2026-09-04 : « On ne sait pas attribuer les voix avec
    # uniquement 3 phrases affichées. » Attribuer les voix d'une réunion d'une
    # heure et demie n'est pas un geste bref — c'est une séance de travail où
    # l'on lit plusieurs endroits du transcript et où l'on ÉCOUTE. Une modale
    # de 44 rem ne porte ni 215 répliques, ni un lecteur, ni les sélecteurs.
    #
    # Ce n'est pas une entorse à D14 : D14 protège les gestes BREFS de la page
    # de réunion, et celui-ci n'en est pas un.
    # #1110 — l'écran n'invente aucune liste : `candidates`, `contact_candidates`
    # et `attended_candidate_ids` viennent du MODÈLE tels quels ; la page les
    # range, elle ne les décide pas.
    def voices
      @candidates = @transcript.candidates
      @contact_candidates = @transcript.contact_candidates
      @attended_ids = @transcript.attended_candidate_ids
      @lines = @transcript.resolved_lines
      @speakers = @transcript.speakers.to_a
    end

    # Le geste : l'humain tranche (D16). Chaque attribution confirmée enrôle ou
    # enrichit l'empreinte du hub — la garde vit au modèle.
    #
    # #1109 (ISC-1019) — l'écran envoie UNE voix à la fois, en JSON, à chaque
    # changement de sélecteur : fermer l'onglet au milieu d'une séance de vingt
    # minutes ne coûte rien. La forme reste la même (`voices` : { id => user }),
    # si bien qu'un envoi groupé — l'API, un navigateur sans JS — passe par la
    # même porte.
    def update_voices
      # Les clés sont des identifiants de VOIX : la liste est dynamique par
      # construction, donc on ne « permit » rien — on lit clé par clé, et on
      # refuse tout ce qui n'est pas un scalaire (une structure imbriquée n'a
      # aucune raison d'arriver là, sinon forgée).
      touchees = attributions.filter_map do |id, user_id|
        voix = @transcript.speakers.find_by(id: id)
        next if voix.nil?

        voix.attribuer!(user_id)
        voix
      end
      MeetingTranscript.diffuser(@entry)

      respond_to do |format|
        format.json { render json: etat_attribution(touchees) }
        format.any { redirect_to voices_schedule_entry_transcript_path(@recording) }
      end
    end

    # #1109 (ISC-1017) — L'ENREGISTREMENT, pour l'écoute réplique par réplique.
    #
    # La frontière est celle de la PAGE (`visible_recording!`, posé par
    # `set_entry`) : un lecteur d'un autre hub ne franchit pas la porte. Ce
    # qu'on rend est une URL de service à durée de vie courte — l'adresse
    # DURABLE est celle-ci, gardée ; celle du stockage périme.
    def audio_file
      return head :not_found unless @transcript.audio.attached?

      ActiveStorage::Current.url_options = { protocol: request.protocol,
                                             host: request.host, port: request.optional_port }
      redirect_to @transcript.audio.url(expires_in: 1.hour, disposition: "inline"),
                  allow_other_host: true
    end

    # #1110 (ISC-1023) — LA PERSONNE EXTÉRIEURE, créée et attribuée d'un geste.
    # Le contrôleur ne décide de rien : `Contact.trouver_ou_creer_personne!`
    # retrouve avant de créer (au modèle, pour que l'API et la console en
    # profitent) et `attribuer!` garde la porte. On rend du JSON — le sélecteur
    # doit recevoir sa nouvelle option sans que l'écran soit rechargé.
    def create_contact
      voix = @transcript.speakers.find_by(id: params[:speaker_id])
      return refus_contact(t("meeting_transcript.erreur_voix_inconnue"), :not_found) if voix.nil?

      nom = params[:full_name].to_s.squish
      return refus_contact(t("meeting_transcript.erreur_contact_nom")) if nom.blank?

      # Le geste vit au MODÈLE (`attribuer_contact!`, hub du TRANSCRIPT) : l'API
      # emprunte la même porte.
      contact = @transcript.attribuer_contact!(voix, nom: nom, email: params[:email])
      render json: contact_paye(voix, contact)
    rescue ActiveRecord::RecordInvalid => e
      refus_contact(e.record.errors.full_messages.to_sentence)
    end

    # Relancer après un échec — ou le jour où la chaîne serveur arrive enfin.
    # (`retry` est un mot-clé Ruby : la route s'appelle `retry`, l'action non.)
    def relance
      return renvoyer(alert: t("meeting_transcript.erreur_relance")) unless @transcript.audio.attached?

      @transcript.relancer!
      renvoyer(notice: t("meeting_transcript.flash_relance"))
    end

    # Le fichier, tel qu'il serait redéposé ailleurs : la MÊME forme plate
    # `{speaker, text}` — avec les noms attribués, qui est ce qui a de la valeur
    # une fois le travail fait.
    def download
      send_data JSON.pretty_generate(@transcript.resolved_lines),
                filename: "transcript-#{@recording.id}.json", type: "application/json",
                disposition: "attachment"
    end

    private

    # `voices` : { "<id de voix>" => "<id de personne ou vide>" }. Lu clé par
    # clé, jamais « permit! » : les clés sont des identifiants, pas un schéma.
    def attributions
      demandes = params[:voices]
      return {} unless demandes.respond_to?(:each_key)

      demandes.each_key.to_h do |id|
        valeur = demandes[id]
        raise MeetingTranscript::InvalidPayload unless valeur.nil? || valeur.is_a?(String) || valeur.is_a?(Integer)

        [ id, valeur ]
      end
    end

    # Ce dont l'écran a besoin pour poser le nouveau nom SANS rechargement :
    # l'option à ajouter aux sélecteurs, le nom à peindre sur les répliques de
    # cette voix, et le compteur RÉDIGÉ par le serveur (le pluriel est une
    # affaire d'i18n, jamais de JavaScript).
    def contact_paye(voix, contact)
      @transcript.reload
      { option: { value: "contact:#{contact.id}", label: contact.display_name },
        voice: { label: voix.label, name: voix.reload.display_name },
        counter: t("meeting_transcript.compteur_attribution",
                   count: @transcript.voices_attributed, total: @transcript.voices_total) }
    end

    def refus_contact(message, statut = :unprocessable_content)
      render json: { error: message }, status: statut
    end

    def set_entry
      @recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      @entry = @recording.recordable
    end

    def set_transcript
      @transcript = @entry.meeting_transcript
      head :not_found if @transcript.nil?
    end

    def renvoyer(notice: nil, alert: nil)
      redirect_to schedule_entry_path(@recording), notice: notice, alert: alert
    end

    # #1109 (ISC-1018) — CE QUE L'ÉCRAN A BESOIN DE SAVOIR après une
    # attribution : le nom à poser sur toutes les répliques de la voix, et le
    # compteur, RÉDIGÉ ICI. Le pluriel est une affaire d'i18n, jamais de
    # JavaScript.
    def etat_attribution(touchees)
      @transcript.speakers.reset
      {
        voices: touchees.map do |voix|
          { id: voix.id, label: voix.label, name: voix.display_name,
            attributed: voix.attributed?, recognized: voix.recognized }
        end,
        attributed: @transcript.voices_attributed,
        total: @transcript.voices_total,
        counter: t("meeting_transcript.compteur_attribution",
                   count: @transcript.voices_attributed, total: @transcript.voices_total)
      }
    end

    def pas_une_reunion = renvoyer(alert: t("flash.schedule_entries.not_a_meeting"))
    def charge_invalide = renvoyer(alert: t("meeting_transcript.erreur_format"))
    def pipeline_occupe = renvoyer(alert: t("meeting_transcript.erreur_en_cours"))

    # Le refus nommé voyage jusqu'à l'écran par les deux chemins : en JSON pour
    # le sélecteur qui vient de changer, en flash pour une soumission ordinaire.
    def pas_un_participant
      respond_to do |format|
        format.json { render json: { error: t("meeting_transcript.erreur_participant") }, status: :unprocessable_entity }
        format.any { renvoyer(alert: t("meeting_transcript.erreur_participant")) }
      end
    end
  end
end
