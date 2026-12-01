# Phase 7 — TABLEUR des variétés / cultivars. Grille (nom latin, espèce, notes
# gustatives, maturité…) + filtres (recherche, espèce, dégustation). Fiche = show.
class Planto::VarietiesController < Planto::BaseController
  include Planto::Griddable # gate new/create/cell/update/batch (ne PAS re-déclarer ici)

  def index
    @species_list = Plant::Species.alphabetical
    @records = paginate(filtered_scope)
  end

  def show
    @variety = Plant::Variety.includes(:common_names, :references, :photos, species: :genus, notes: :contributor)
                             .find(params[:id])
  end

  def new
    @variety = Plant::Variety.new(species_id: params[:species_id])
    @species_list = Plant::Species.alphabetical
  end

  def create
    @variety = Plant::Variety.new(variety_params)
    if @variety.save
      Event.create!(actor: Current.user, target: @variety, action: "planto.created", details: {})
      redirect_to planto_variety_path(@variety), notice: t("planto.form.variety_created", name: @variety.latin_name)
    else
      @species_list = Plant::Species.alphabetical
      render :new, status: :unprocessable_content
    end
  end

  private

  def variety_params
    params.require(:variety).permit(:latin_name, :species_id, :common_names_fr, :taste_rating,
                                    :maturity, :fruit_size, :description,
                                    # V1.x T5 — surcharge de croissance par cultivar.
                                    :maturity_years, :production_start_year)
  end

  def resource_key = :variety
  def base_scope = Plant::Variety.all
  def find_record = Plant::Variety.find(params[:id])

  def filtered_scope
    scope = base_scope.includes(species: :genus)
    scope = scope.matching(params[:q]) if params[:q].present?
    scope = scope.where(species_id: params[:species_id]) if params[:species_id].present?
    scope = scope.where.not(taste_rating: nil) if params[:taste] == "yes"
    scope.order(Arel.sql("LOWER(plant_varieties.latin_name) #{params[:dir] == 'desc' ? 'DESC' : 'ASC'}"))
  end

  def grid_columns
    @grid_columns ||= [
      { key: :latin_name, type: :text, link: :show, width: "w-64", sort: "latin" },
      { key: :species_id, type: :assoc, options: species_options, display: ->(r) { r.species&.latin_name }, filter: :species_id },
      { key: :common_names_fr, type: :text, width: "w-44" },
      { key: :taste_rating, type: :rating },
      { key: :maturity, type: :text, width: "w-32" },
      { key: :fruit_size, type: :text, width: "w-28" },
      { key: :productivity, type: :text, width: "w-28" },
      { key: :disease_resistance, type: :text, width: "w-40" }
    ]
  end

  def species_options = @species_options ||= Plant::Species.alphabetical.pluck(:latin_name, :id)

  def grid_index_path(q = {}) = planto_varieties_path(q)
  def grid_batch_path = batch_planto_varieties_path
  def grid_cell_path(record, field, **opts) = cell_planto_variety_path(record, field: field, **opts)
  def grid_update_path(record) = planto_variety_path(record)
  def grid_show_path(record) = planto_variety_path(record)
  helper_method :grid_index_path, :grid_batch_path, :grid_cell_path, :grid_update_path, :grid_show_path
end
