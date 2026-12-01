module Uploads
  # Docs & Files (ISC-1293→1300, #1259) — « Transcrire ce fichier audio ».
  #
  # Ce contrôleur ne DÉCIDE de rien : les deux refus (le fichier n'a pas de son,
  # une transcription est déjà en vol) vivent au modèle — `UploadTranscription
  # .lancer!` — et la garde d'accès au projet vit dans `ProjectWriteGuarded`,
  # sur le chemin que toute écriture emprunte. Il les TRADUIT en flash.
  #
  # La frontière de lecture est celle de la page du fichier
  # (`visible_recording!`) : quiconque VOIT le fichier peut demander la frame
  # d'actions ; seul un membre du projet peut lancer, parce que c'est le modèle
  # qui le dit.
  class TranscriptsController < ApplicationController
    before_action :require_hub
    before_action :set_upload

    rescue_from UploadTranscription::Processing, with: :deja_en_cours
    rescue_from UploadTranscription::NotTranscribable, with: :pas_un_media

    # ISC-1294 — lancer. ISC-1300/D4 — relancé sur un fichier déjà transcrit,
    # c'est « Retranscrire » : une NOUVELLE transcription, donc un nouveau
    # document, jamais un écrasement du premier.
    def create
      transcription = UploadTranscription.lancer!(upload: @upload, by: Current.user)
      UploadTranscriptionJob.perform_later(transcription.id)
      renvoyer(notice: t("upload_transcription.flash_lancee"))
    end

    # ISC-1299 — relancer après un échec, ou le jour où la chaîne serveur
    # arrive enfin. La MÊME transcription repart : son `work` est conservé, donc
    # le pipeline reprend à la première tranche manquante.
    def relance
      transcription = @upload.transcriptions.first
      return renvoyer(alert: t("upload_transcription.erreur_rien_a_relancer")) if transcription.nil?

      UploadTranscriptionJob.perform_later(transcription.relancer!.id)
      renvoyer(notice: t("upload_transcription.flash_relancee"))
    end

    # ISC-1295 — LES AFFORDANCES, rendues PAR UTILISATEUR.
    #
    # Elles portent un jeton CSRF, donc elles ne peuvent pas voyager dans la
    # diffusion Turbo (rendue hors requête, le jeton serait faux — c'est la même
    # frontière à deux étages que les réunions). La pastille d'état, elle, est
    # diffusée ; et comme la diffusion réinsère cette frame dans le DOM, Turbo la
    # recharge tout seul : l'action suit l'état en direct, avec un jeton juste.
    def actions
      render :actions, layout: false
    end

    private

    def set_upload
      @recording = visible_recording!("Upload", params[:upload_id])
      @upload = @recording.recordable
    end

    def renvoyer(notice: nil, alert: nil)
      redirect_to upload_path(@recording), notice: notice, alert: alert
    end

    def deja_en_cours = renvoyer(alert: t("upload_transcription.erreur_en_cours"))
    def pas_un_media = renvoyer(alert: t("upload_transcription.erreur_type"))
  end
end
