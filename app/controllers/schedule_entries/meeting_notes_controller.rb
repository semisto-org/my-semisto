module ScheduleEntries
  # T4 Réunions (ISC-812) — MA note de réunion, ressource SINGULIÈRE de
  # l'événement : il n'y a pas d'id à connaître, la note est celle du lecteur,
  # créée implicitement à la première écriture (patron du bloc-notes « Mes
  # notes » de la barre du bas). La réponse est un 204 : le pad est déjà à
  # l'écran chez l'acteur, et les AUTRES reçoivent la mise à jour par la
  # diffusion du modèle (D6).
  #
  # La garde auteur vit AU MODÈLE (`MeetingNote`) — ce contrôleur n'écrit que
  # la note de `Current.user`, mais si un chemin la contournait, le modèle
  # lèverait `NotAuthor` et on répondrait 403, jamais 500.
  class MeetingNotesController < ApplicationController
    before_action :require_hub
    before_action :set_entry

    rescue_from MeetingNote::NotAuthor, with: -> { head :forbidden }

    # ISC-1049 — chaque refus d'import a SON message. La table vit ici parce
    # que c'est l'écran qui parle français ; l'API traduit les mêmes exceptions
    # en codes d'erreur, depuis la même liste d'exceptions nommées.
    ERRORS = {
      WordImport::MissingFile => :erreur_manquant,
      WordImport::UnsupportedFile => :erreur_type,
      WordImport::TooLarge => :erreur_trop_lourd,
      WordImport::Unreadable => :erreur_illisible,
      WordImport::EmptyDocument => :erreur_vide
    }.freeze

    def update
      note = @entry.meeting_notes.find_or_initialize_by(user_id: Current.user.id)
      note.update!(body: params.require(:meeting_note)[:body])
      head :no_content
    rescue ActiveRecord::RecordNotUnique
      # Deux autosaves qui se croisent à la première écriture : l'unicité de la
      # base tranche, on rejoue sur la ligne gagnante.
      retry
    end

    # ISC-1047/1048 (#1162) — IMPORTER SES NOTES DEPUIS WORD.
    #
    # Le geste change la SOURCE du texte, pas la porte : on convertit le .docx
    # puis on écrit par le MÊME `find_or_initialize_by(user_id:) → update!`
    # que l'autosave. La garde auteur du modèle et ses diffusions (liste,
    # modale des autres) jouent d'elles-mêmes — rien n'est recopié ici.
    #
    # La réponse remplace le wrapper « meeting-note-mine » de l'auteur (donc
    # l'éditeur SE REMPLIT, et la modale d'import, qui vit dedans, se referme
    # en même temps qu'elle est remplacée par une neuve). Un refus, lui, ne
    # touche à rien : il repeint la seule zone d'erreur de la modale.
    def import
      document = WordImport.read!(params[:file])
      note = @entry.meeting_notes.find_or_initialize_by(user_id: Current.user.id)
      note.update!(body: imported_body(note, document))
      accuse(note, document)
    rescue ActiveRecord::RecordNotUnique
      retry
    rescue WordImport::Error => e
      refusal(e)
    end

    private

    # `replace` écrase, `append` (le défaut) recolle — sans coller deux blocs
    # vides (`WordImport.joindre` rabote la fin de l'existant).
    def imported_body(note, document)
      return document.to_html if params[:mode].to_s == "replace"

      WordImport.attach(note.body&.body&.to_html, document.to_html)
    end

    def accuse(note, document)
      @note = note.reload
      @current_status = t("meeting_notes.import.accuse", file: params[:file].original_filename)
      @warnings = document.warnings
      respond_to do |format|
        format.turbo_stream
        format.any { redirect_to schedule_entry_path(@recording), notice: @current_status }
      end
    end

    # Chaque refus a SON message — « ce n'est pas un .docx » n'est pas « le
    # fichier est trop lourd », et l'un dit quoi faire quand l'autre dit
    # d'attendre. La note n'est pas touchée.
    def refusal(error)
      @message = t("meeting_notes.import.#{ERRORS.fetch(error.class, :unreadable_error)}")
      respond_to do |format|
        format.turbo_stream { render :import_refused, status: :unprocessable_entity }
        format.any { redirect_to schedule_entry_path(@recording), alert: @message }
      end
    end


    def set_entry
      @recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      @entry = @recording.recordable
    end
  end
end
