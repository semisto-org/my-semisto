class DocumentsController < ApplicationController
  before_action :require_hub

  def new
    @vault = visible_recording!("Vault", params[:vault_id])
    # Le composeur vit dans l'app React (`RedirectionReact`), sauf pour une session Academy, un outil
    # éteint ou un dossier que l'écran React ne lit pas : la page v1 reste alors servie.
    return if redirige_recording_du_coffre_vers_react(@vault)

    @document = Document.new
    @members = @vault.bucket.assignable_users.to_a
  end

  # ISC-147/148/159 — "Post this doc" publishes the document and runs the notify-chooser;
  # "Save a draft" stores it as a Draft scoped to this vault (ISC-47 coherence) instead.
  def create
    vault = visible_recording!("Vault", params[:vault_id])
    attrs = params.require(:document).permit(:title, :body, :voice_note)

    if params[:commit_action] == "draft" || params[:commit_action] == "schedule"
      # ISC-159 — programmer, c'est enregistrer un brouillon AVEC une date. Un
      # brouillon programmé reste un brouillon : modifiable, annulable.
      publish_at = scheduled_publication_time(params[:publish_at])
      if params[:commit_action] == "schedule" && publish_at.nil?
        return redirect_to new_vault_document_path(vault), alert: t("flash.documents.schedule_needs_date")
      end

      Draft.compose!(user: Current.user, hub: current_hub, kind: "document", destination: vault,
                     title: attrs[:title], body: attrs[:body], publish_at: publish_at,
                     notify: params[:notify], notify_user_ids: params[:notify_user_ids])
      notice = publish_at ? t("flash.documents.scheduled", at: l(publish_at, format: :short)) : t("flash.documents.draft_saved")
      return redirect_to vault_path(vault), notice: notice
    end

    # Parité interface ↔ API — la publication vit au modèle (`Document.post!`).
    # Parité 1056 (« partout où l'on tape ») — le composer de document porte le
    # micro. Un brouillon, lui, ne garde pas la note : le modèle Draft n'a que
    # titre + corps, la note ne survit qu'à la publication directe.
    recording = Document.post!(vault, creator: Current.user, title: attrs[:title], body: attrs[:body],
                                      notify: params[:notify], notify_user_ids: params[:notify_user_ids]) do |rec|
      rec.recordable.update!(voice_note: attrs[:voice_note]) if attrs[:voice_note].present?
    end
    redirect_to document_path(recording), notice: t("flash.documents.created")
  end

  # ISC-159 — l'heure saisie est celle du HUB (`Draft.publish_time_in`).
  def scheduled_publication_time(raw) = Draft.publish_time_in(current_hub, raw)

  def show
    @document = visible_recording!("Document", params[:id])
    # La page d'un document vit dans l'app React (`RedirectionReact`), sauf pour une session Academy,
    # un outil éteint, la corbeille ou un document hors d'un coffre visible : la page v1 reste alors servie.
    return if redirige_recording_du_coffre_vers_react(@document)

    @comments = @document.comments.includes(:recordable, :creator) # ISC-365
  end

  def edit
    @document = visible_recording!("Document", params[:id])
    # Un document de la Bibliothèque se modifie depuis sa visionneuse React.
    return if @document.bucket.is_a?(Library) && redirige_element_du_collectif(@document)
    # « Modifier » vit dans l'app React (titre, texte et fichiers joints). La v1
    # garde la note vocale d'un document qui en porte une, et les projets Academy.
    return if @document.bucket&.kind == "academy" || @document.recordable.voice_note.attached?
    # Un corps qui porte une pièce non-fichier (filet, fichier supprimé, image distante)
    # ne se réécrit qu'ici : l'éditeur de l'app ne saurait pas la garder.
    return unless FilDuRecording.source_editable_avec_pieces?(@document.recordable.body)
    # La page d'un événement, la corbeille, un dossier à la corbeille ou un outil éteint : l'éditeur
    # React répondrait 404, la v1 garde « Modifier ».
    return unless recording_du_coffre_lisible_en_react?(@document)

    redirect_to "/app/projets/#{@document.bucket_id}/documents/document/#{@document.id}/modifier"
  end

  def update
    recording = visible_recording!("Document", params[:id])
    doc = recording.recordable
    attrs = params.require(:document).permit(:title, :body, :voice_note, :remove_voice_note)
    # Parité interface ↔ API — la révision (version d'avant, titre, corps,
    # trace) vit au modèle (`Document#revise!`).
    doc.revise!(author: Current.user, title: attrs[:title], body: attrs[:body]) do
      # Même règle qu'au message : ré-enregistrer remplace (has_one), la case
      # « Retirer » purge, et une nouvelle note gagne sur la case cochée.
      if attrs[:voice_note].present?
        doc.update!(voice_note: attrs[:voice_note])
      elsif attrs[:remove_voice_note] == "1"
        doc.voice_note.purge
      end
    end
    redirect_to document_path(recording), notice: t("flash.documents.updated")
  end
end
