# v2 : rouvrir un brouillon dans le composeur React de son genre (« Continuer
# la rédaction », `drafts#edit` en v1, #788). Le brouillon est le MIEN, dans le
# hub du projet, de ce genre, et vise la destination que le composeur a résolue
# (le tableau ou le dossier) : tout autre identifiant répond 404, comme un
# brouillon d'un autre.
#
# Les trois gestes de l'écran d'édition v1, sur le brouillon lui-même :
#   · enregistrer : titre, corps, catégorie et « qui est prévenu » rejoués
#     (`Draft#apply_composer_choices`), la programmation gardée ;
#   · programmer : la même chose, avec la date ;
#   · publier : enregistrer d'abord, puis `Draft#publish!`, le SEUL chemin de
#     publication (celui du job d'échéance) ; il détruit le brouillon.
module DraftResumption
  extend ActiveSupport::Concern

  private

  def resumed_draft(hub, kind, destination)
    id = params[:draft_id]
    return nil if id.blank?
    # Un identifiant, jamais une liste ni un objet : `find` en rendrait un
    # tableau, et la suite lèverait (500) au lieu d'un 404.
    raise ActiveRecord::RecordNotFound unless id.is_a?(String) || id.is_a?(Integer)

    draft = Current.user.drafts.where(hub: hub, kind: kind).find_by(id: id)
    # Un brouillon sans destination (né dans « Nouveau brouillon », ou d'avant
    # #787) s'adopte ici : le composeur lui donne la sienne à l'enregistrement.
    raise ActiveRecord::RecordNotFound unless draft && (draft.homeless? || draft.destination.id == destination.id)
    # Un corps que l'éditeur React ne relit pas se reprend en v1 (`MyDrafts`
    # y envoie) : l'enregistrer d'ici écrirait le corps dépouillé.
    raise ActiveRecord::RecordNotFound unless RichEditor.readable_back?(draft.body)

    draft
  end

  # `time_zone` : le fuseau du hub, dans lequel l'écran lit et saisit la date
  # de programmation (`Draft.publish_time_in`).
  # Le corps sort avec ses fichiers joints (`<action-text-attachment sgid>`), que
  # l'éditeur garde, en joint et en retire.
  def draft_json(draft)
    Api::V1::Content::DraftsController.draft_json(draft)
      .merge(body: RichBodyWithAttachments.source_html(draft.body), time_zone: draft.hub.timezone)
  end

  # Rend la réponse du geste ; `published_kind` dit comment nommer ce qui est né.
  def resume_draft(draft, hub, published_kind:, destination: nil)
    action = params[:commit_action].presence || "publish"
    return render_error("invalid", :unprocessable_content, field: "commit_action") unless %w[publish draft schedule].include?(action)

    # Titre, corps et date sont du texte : une liste ou un objet est refusé
    # sur son champ, comme une valeur invalide de l'écran.
    %i[title body publish_at].each do |field|
      next if params[field].nil? || params[field].is_a?(String)

      return render_error("invalid", :unprocessable_content, field: field.to_s)
    end

    if action == "schedule"
      publish_at = Draft.publish_time_in(hub, params[:publish_at])
      return render_error("publish_at_required", :unprocessable_content) if publish_at.nil?
      return render_error("publish_at_past", :unprocessable_content) if publish_at <= Time.current

      draft.publish_at = publish_at
    end
    return render_error("title_required", :unprocessable_content) if action == "publish" && params[:title].blank?
    if action != "publish" && Nokogiri::HTML5.fragment(params[:body].to_s).text.strip.empty?
      return render_error("body_required", :unprocessable_content)
    end

    draft.title = params[:title]
    # Fichiers gardés, neufs (envoi direct à moi dans ce hub) ou retirés.
    draft.body = RichBodyWithAttachments.resolve(params[:body].to_s, user: Current.user, hub: hub, existing: RichBodyWithAttachments.sgids_of(draft.body))
    adopt_destination(draft, destination)
    category = params.key?(:category_id) ? params[:category_id] : draft.message_category_id
    category = nil unless category.nil? || category.is_a?(String) || category.is_a?(Integer)
    draft.apply_composer_choices(category_id: category, notify: params[:notify], notify_user_ids: params[:notify_user_ids])
    draft.save!
    return render(json: { draft: { id: draft.id, publish_at: draft.publish_at&.iso8601 } }) unless action == "publish"

    recording = draft.publish!
    return render_error("destination_gone", :unprocessable_content) if recording.nil?

    render json: { published_kind => { id: recording.id } }, status: :created
  end

  # Un brouillon sans destination prend celle du composeur qui le reprend.
  def adopt_destination(draft, destination)
    return if destination.nil? || !draft.homeless?

    draft.document? ? draft.vault_recording = destination : draft.message_board_recording = destination
  end
end
