class PaletteItemsController < ApplicationController
  before_action :require_hub

  def create
    palette = visible_recording!("Palette", params[:palette_id])
    p = params.require(:palette_item).permit(:name, :common_name, :strata, :quantity, :unit_price_euros, :external_variety_id)
    Recording.compose!(
      bucket: palette.bucket, creator: Current.user, parent: palette,
      recordable: PaletteItem.new(
        name: p[:name], common_name: p[:common_name], strata: p[:strata],
        quantity: (p[:quantity].presence || 1), unit_price_cents: (p[:unit_price_euros].to_f * 100).round,
        external_variety_id: p[:external_variety_id],
        # ISC-221 — rattachement automatique quand le nom saisi EST une variété du
        # catalogue. Pas de champ caché à tenir synchronisé : le nom latin est déjà
        # l'identifiant naturel, et un nom hors catalogue reste accepté tel quel.
        variety: Plant::Variety.find_by("LOWER(latin_name) = ?", p[:name].to_s.strip.downcase)
      ),
      title: p[:name]
    )
    redirect_to palette_path(palette), notice: t("flash.palette_items.added")
  end
end
