# 7b.4-V1.x T3 (D7) — page canonique d'un devis. Sa fiche réelle vit sous son
# design (`/conceptio/designs/:id/quotes/:id`), mais l'activité, la recherche et
# les mentions ne savent construire qu'un lien à UN argument : cette route est
# leur porte d'entrée. Même patron que `ConceptsController`.
class QuotesController < ApplicationController
  def show
    recording = visible_recordings.active.where(recordable_type: "Quote").find(params[:id])
    redirect_to project_quote_path(recording.bucket, recording)
  end
end
