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
module RepriseDeBrouillon
  extend ActiveSupport::Concern

  private

  def brouillon_repris(hub, kind, destination)
    return nil if params[:draft_id].blank?

    draft = Current.user.drafts.where(hub: hub, kind: kind).find(params[:draft_id])
    raise ActiveRecord::RecordNotFound unless draft.destination&.id == destination.id

    draft
  end

  def brouillon_json(draft) = Api::V1::Contenu::DraftsController.draft_json(draft)

  # Rend la réponse du geste ; `publie` dit comment nommer ce qui est né.
  def reprendre_brouillon(draft, hub, publie:)
    action = params[:commit_action].presence || "publish"
    return render_error("invalid", :unprocessable_content, field: "commit_action") unless %w[publish draft schedule].include?(action)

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
    draft.body = params[:body].to_s
    categorie = params.key?(:category_id) ? params[:category_id] : draft.message_category_id
    draft.apply_composer_choices(category_id: categorie, notify: params[:notify], notify_user_ids: params[:notify_user_ids])
    draft.save!
    return render(json: { draft: { id: draft.id, publish_at: draft.publish_at&.iso8601 } }) unless action == "publish"

    recording = draft.publish!
    return render_error("destination_gone", :unprocessable_content) if recording.nil?

    render json: { publie => { id: recording.id } }, status: :created
  end
end
