class PalettesController < ApplicationController
  before_action :require_hub

  def show
    @palette = visible_recording!("Palette", params[:id])
    @items = @palette.children.where(recordable_type: "PaletteItem").active.order(:created_at)
  end
end
