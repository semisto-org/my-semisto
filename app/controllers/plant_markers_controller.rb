class PlantMarkersController < ApplicationController
  before_action :require_hub

  def create
    concept = visible_recording!("Concept", params[:concept_id])
    p = params.require(:plant_marker).permit(:x, :y, :number, :species_name, :diameter_cm, :palette_item_id)
    Recording.compose!(
      bucket: concept.bucket, creator: Current.user, parent: concept,
      recordable: PlantMarker.new(
        x: p[:x], y: p[:y], number: p[:number].presence, species_name: p[:species_name],
        diameter_cm: p[:diameter_cm].presence, palette_item_id: p[:palette_item_id].presence
      ),
      title: p[:species_name]
    )
    redirect_to concept_path(concept), notice: t("flash.plant_markers.added")
  rescue ActiveRecord::RecordInvalid
    # ISC-26 — un item d'un autre projet est refusé à la SPINE ; on le dit.
    redirect_to concept_path(concept), alert: t("flash.plant_markers.item_etranger")
  end
end
