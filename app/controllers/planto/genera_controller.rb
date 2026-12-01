# Phase 7 — TABLEUR des genres. Grille simple (nom latin, nom commun, description,
# Wikipédia) + nombre d'espèces. Édition inline/batch grant-gatée ; fiche = show.
class Planto::GeneraController < Planto::BaseController
  include Planto::Griddable # gate new/create/cell/update/batch (ne PAS re-déclarer ici)

  def index
    @records = paginate(filtered_scope)
  end

  def show
    @genus = Plant::Genus.includes(:common_names, :references, :photos, :species).find(params[:id])
  end

  def new
    @genus = Plant::Genus.new
  end

  def create
    @genus = Plant::Genus.new(genus_params)
    if @genus.save
      Event.create!(actor: Current.user, target: @genus, action: "planto.created", details: {})
      redirect_to planto_genera_path(@genus), notice: t("planto.form.genus_created", name: @genus.latin_name)
    else
      render :new, status: :unprocessable_content
    end
  end

  private

  def genus_params
    params.require(:genus).permit(:latin_name, :common_name, :description, :wikipedia_url)
  end

  def resource_key = :genus
  def base_scope = Plant::Genus.all
  def find_record = Plant::Genus.find(params[:id])

  def filtered_scope
    scope = base_scope.left_joins(:species)
                      .select("plant_genera.*, COUNT(plant_species.id) AS species_count")
                      .group("plant_genera.id")
    scope = scope.merge(Plant::Genus.matching(params[:q])) if params[:q].present?
    scope.order(Arel.sql("LOWER(plant_genera.latin_name) #{params[:dir] == 'desc' ? 'DESC' : 'ASC'}"))
  end

  def grid_columns
    @grid_columns ||= [
      { key: :latin_name, type: :text, link: :show, width: "w-56", sort: "latin" },
      { key: :common_name, type: :text, width: "w-48" },
      { key: :description, type: :textarea, width: "w-96" },
      { key: :wikipedia_url, type: :text, width: "w-64" }
    ]
  end

  def grid_index_path(q = {}) = planto_genera_index_path(q)
  def grid_batch_path = batch_planto_genera_index_path
  def grid_cell_path(record, field, **opts) = cell_planto_genera_path(record, field: field, **opts)
  def grid_update_path(record) = planto_genera_path(record)
  def grid_show_path(record) = planto_genera_path(record)
  helper_method :grid_index_path, :grid_batch_path, :grid_cell_path, :grid_update_path, :grid_show_path
end
