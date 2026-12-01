# Phase 7 — TABLEUR des espèces (le cœur de Planto). Grille lignes × colonnes,
# filtres (recherche, genre, type, strate, comestibilité), tri, pagination,
# édition inline + batch (grant-gatée). La fiche riche est le drill-down (show).
class Planto::SpeciesController < Planto::BaseController
  include Planto::Griddable # gate new/create/cell/update/batch (ne PAS re-déclarer ici)

  SORTS = { "latin" => "LOWER(plant_species.latin_name)", "edible" => "edible_rating",
            "type" => "plant_type" }.freeze

  def index
    @genera = Plant::Genus.alphabetical
    @records = paginate(filtered_scope)
  end

  def show
    @species = Plant::Species.includes(:genus, :varieties, :common_names, :references, :photos, notes: :contributor)
                             .find(params[:id])
  end

  # Ajout d'une espèce : formulaire court (l'épicentre — nom, genre, type). Le
  # reste de la fiche s'enrichit ensuite dans le tableur / la fiche.
  def new
    @species = Plant::Species.new(genus_id: params[:genus_id], plant_type: "tree")
    @genera = Plant::Genus.alphabetical
  end

  def create
    @species = Plant::Species.new(species_params)
    if @species.save
      Event.create!(actor: Current.user, target: @species, action: "planto.created", details: {})
      redirect_to planto_species_path(@species), notice: t("planto.form.species_created", name: @species.latin_name)
    else
      @genera = Plant::Genus.alphabetical
      render :new, status: :unprocessable_content
    end
  end

  private

  def species_params
    params.require(:species).permit(:latin_name, :genus_id, :common_names_fr, :plant_type,
                                    :strate, :edible_rating, :medicinal_rating, :description,
                                    # V1.x T5 (§8) — croissance : les deux données
                                    # qui font pousser le jardin dans la vue temporelle.
                                    :maturity_years, :production_start_year)
  end

  def resource_key = :species

  def base_scope = Plant::Species.all

  def find_record = Plant::Species.find(params[:id])

  # Anti-N+1 : le genre est chargé pour chaque ligne (colonne « genre »).
  def filtered_scope
    scope = base_scope.includes(:genus)
    scope = scope.matching(params[:q]) if params[:q].present?
    scope = scope.where(genus_id: params[:genus_id]) if params[:genus_id].present?
    scope = scope.where(plant_type: params[:plant_type]) if params[:plant_type].present?
    scope = scope.where(strate: params[:strate]) if params[:strate].present?
    scope = scope.where.not(edible_rating: nil) if params[:edible] == "yes"
    scope = scope.where(edible_rating: nil) if params[:edible] == "no"
    # ISC-801 — arrivée depuis le tableau de bord : « les fiches muettes sur CE
    # critère ». La liste close des champs sert de garde (jamais de colonne libre).
    if Plant::Knowledge::DESIGN_FIELDS.include?(params[:unknown])
      scope = scope.merge(Plant::Knowledge.unknown_scope(params[:unknown]))
    end
    scope.order(order_clause)
  end

  def order_clause
    col = SORTS[params[:sort]] || SORTS["latin"]
    dir = params[:dir] == "desc" ? "DESC" : "ASC"
    Arel.sql("#{col} #{dir} NULLS LAST")
  end

  def grid_columns
    @grid_columns ||= [
      { key: :latin_name, type: :text, link: :show, width: "w-56", sort: "latin" },
      { key: :genus_id, type: :assoc, options: genus_options, display: ->(r) { r.genus&.latin_name }, filter: :genus_id },
      { key: :common_names_fr, type: :text, width: "w-44" },
      { key: :plant_type, type: :select, options: opts(Plant::Species::PLANT_TYPES), scope: "plant_type", filter: :plant_type, sort: "type" },
      { key: :strate, type: :select, options: opts(Plant::Species::STRATES), scope: "strate", filter: :strate },
      { key: :edible_rating, type: :rating, sort: "edible" },
      { key: :medicinal_rating, type: :rating },
      { key: :foliage_type, type: :select, options: opts(Plant::Species::FOLIAGE_TYPES), scope: "foliage_type" },
      { key: :life_cycle, type: :select, options: opts(Plant::Species::LIFE_CYCLES), scope: "life_cycle" },
      { key: :hardiness, type: :text, width: "w-24" },
      { key: :soil_moisture, type: :select, options: opts(Plant::Species::SOIL_MOISTURES), scope: "soil_moisture" },
      { key: :is_invasive, type: :boolean }
    ]
  end

  def opts(values) = values.map { |v| [ v, v ] }
  def genus_options = @genus_options ||= Plant::Genus.alphabetical.pluck(:latin_name, :id)

  # Helpers de chemin (découplent le template partagé du nommage de route).
  def grid_index_path(q = {}) = planto_species_index_path(q)
  def grid_batch_path = batch_planto_species_index_path
  def grid_cell_path(record, field, **opts) = cell_planto_species_path(record, field: field, **opts)
  def grid_update_path(record) = planto_species_path(record)
  def grid_show_path(record) = planto_species_path(record)
  helper_method :grid_index_path, :grid_batch_path, :grid_cell_path, :grid_update_path, :grid_show_path
end
