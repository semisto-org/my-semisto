# ISC-157 — "Or link to files from…" : create a cloud link inside a Vault, with the
# same notify-chooser as a document post. The link is a recordable, so it inherits the
# spine; it opens in its origin service (access required there). No file is stored here.
class CloudLinksController < ApplicationController
  before_action :require_hub

  def new
    @vault = visible_recording!("Vault", params[:vault_id])
    # Le composeur vit dans l'app React (`ReactRedirect`), sauf pour une session Academy, un
    # outil éteint, ou un lien ouvert depuis la lentille Academy (`return_to=academio`) : la page v1
    # reste alors servie.
    return if params[:retour].blank? && redirects_recording_to_react(@vault)

    @cloud_link = CloudLink.new
    @members = @vault.bucket.assignable_users.to_a
  end

  # ISC-152 — a cloud link opens its OWN page (metadata + a button through to the
  # origin service), not a modal. Fixes the reachable dead link from the spine
  # (RecordingRouting). The file itself lives in the external service.
  def show
    @cloud_link = visible_recording!("CloudLink", params[:id])
    # La page vit dans l'app React (`ReactRedirect`), sauf pour une session Academy ou un
    # outil éteint : la page v1 reste alors servie.
    return if redirects_recording_to_react(@cloud_link)

    @comments = @cloud_link.comments.includes(:recordable, :creator) # ISC-365
  end

  # #817 — un lien cloud n'était PAS modifiable : une URL fautive était définitive
  # (corbeille + recréation, en perdant ses commentaires et son fil). Titre, URL,
  # notes et service s'éditent maintenant.
  def edit
    @cloud_link = visible_recording!("CloudLink", params[:id])
    # Un lien de la Bibliothèque se modifie depuis sa visionneuse React.
    return if @cloud_link.bucket.is_a?(Library) && redirects_collective_item(@cloud_link)
    # « Modifier ce lien » vit dans l'app React (adresse, titre, service, notes et
    # fichiers joints). La v1 garde les projets Academy et les notes à pièce
    # non-fichier, que l'éditeur de l'app ne saurait pas garder.
    return if @cloud_link.bucket&.kind == "academy" || !RecordingThread.editable_source_with_attachments?(@cloud_link.recordable.notes)

    redirect_to "/app/projects/#{@cloud_link.bucket_id}/documents/link/#{@cloud_link.id}"
  end

  def update
    recording = visible_recording!("CloudLink", params[:id])
    attrs = params.require(:cloud_link).permit(:url, :service, :notes, :title)

    # Parité interface ↔ API — le geste vit au modèle (`CloudLink#revise!`).
    recording.recordable.revised!(actor: Current.user, url: attrs[:url], service: attrs[:service],
                                 notes: attrs[:notes], title: attrs[:title])
    redirect_to cloud_link_path(recording), notice: t("flash.cloud_links.updated")
  rescue ActiveRecord::RecordInvalid => e
    redirect_to edit_cloud_link_path(recording),
                alert: t("flash.cloud_links.update_failed", errors: e.record.errors.full_messages.to_sentence)
  end

  def create
    vault = visible_recording!("Vault", params[:vault_id])
    attrs = params.require(:cloud_link).permit(:url, :service, :notes, :title)
    # Parité interface ↔ API — la publication vit au modèle (`CloudLink.post!`).
    CloudLink.post!(vault, creator: Current.user, url: attrs[:url], service: attrs[:service],
                           notes: attrs[:notes], title: attrs[:title],
                           notify: params[:notify], notify_user_ids: params[:notify_user_ids])
    redirect_to vault_return_path(vault), notice: t("flash.cloud_links.created")
  end
end
