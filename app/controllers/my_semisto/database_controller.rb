module MySemisto
  # Base de données botanique du portail : recherche à facettes et fiches.
  #
  # Filtrer ne recharge QUE l'inventaire : le formulaire vise le frame des
  # résultats, donc le tiroir de filtres, la position de lecture et le focus dans
  # le champ de recherche restent en place. `turbo_action: advance` fait quand même
  # suivre l'URL, si bien qu'une recherche se met en favori et que le retour
  # arrière fonctionne.
  #
  # Les fiches s'ouvrent en MODALE (on en consulte beaucoup d'affilée, revenir à la
  # liste ne doit rien coûter) tout en gardant leur URL propre : la navigation
  # directe sert la page complète, qui se partage par message.
  class DatabaseController < BaseController
    before_action :require_asbl_member!
    RESULTS_FRAME = "ms-db-results".freeze
    MODAL_FRAME   = "ms-db-modal".freeze
    PER_PAGE      = 60

    def index
      @search = ::Plant::SpeciesSearch.new(search_params)
      scope = @search.results
      @total = scope.count
      @page = [ params[:page].to_i, 1 ].max
      @species = scope.offset((@page - 1) * PER_PAGE).limit(PER_PAGE)
      @last_page = [ (@total / PER_PAGE.to_f).ceil, 1 ].max
      @palettes = ::Plant::Palette.accessible_by(current_member).recent
      @columns = ::Plant::TableColumns.for(current_member)
      # Le tiroir s'ouvre de lui-même quand des filtres travaillent — sinon on ne
      # verrait pas ce qui restreint la liste.
      @filters_open = params[:filters].present? ? params[:filters] == "1" : @search.filtered?

      render "results", layout: false if turbo_frame_request_id == RESULTS_FRAME
    end

    # Réglage des colonnes — rendu dans la modale, enregistré sur le profil.
    def columns
      @columns = ::Plant::TableColumns.for(current_member)
    end

    def update_columns
      current_member.update!(plant_table_columns: ::Plant::TableColumns.sanitize(params[:columns]))
      redirect_to my_semisto_path("/database")
    end

    def species
      @species_record = ::Plant::Species
                          .includes(:genus, :varieties, :common_names, :references,
                                    thumbs: { member: { avatar_image_attachment: :blob } },
                                    photos: { image_attachment: :blob })
                          .find(params[:id])
      @palettes = ::Plant::Palette.accessible_by(current_member).recent
      @comments = comments_for(@species_record)
      @modal = turbo_frame_request_id == MODAL_FRAME
      render "species_modal", layout: false if @modal
    end

    def variety
      @variety = ::Plant::Variety.includes(:references, :common_names, species: :genus,
                                          thumbs: { member: { avatar_image_attachment: :blob } },
                                          photos: { image_attachment: :blob })
                                 .find(params[:id])
      @species_record = @variety.species
      @palettes = ::Plant::Palette.accessible_by(current_member).recent
      @comments = comments_for(@variety)
      @modal = turbo_frame_request_id == MODAL_FRAME
      render "variety_modal", layout: false if @modal
    end

    private

    def comments_for(target)
      ::Plant::Comment.where(target: target).includes(:member).chronological
    end

    def search_params
      params.permit(:q, :zone, :height_max, :page, :filters,
                    *::Plant::SpeciesSearch::FLAGS,
                    plant_type: [], exposures: [], edible_parts: [], eco_services_provided: [],
                    soil_moisture: [], foliage_type: [], life_cycle: [], fertility: [],
                    harvest_months: [])
    end
  end
end
