module Conception
  # 7b.4-V1 T4b (ISC-491) — le tiroir « Ajouter une espèce ou variété » : la
  # recherche du CATALOGUE BOTANIQUE (espèces + variétés) et l'ajout d'un
  # specimen avec des défauts raisonnés.
  #
  # #1323 (ISC-1357) — le libellé disait « Ajouter depuis la pépinière » et il
  # mentait : ce tiroir n'a jamais cherché dans la pépinière, il cherche dans le
  # catalogue. La dispo pépinière n'est qu'une pastille par variété (T8a) — elle,
  # elle parle vraiment de la pépinière, et elle reste. Les routes, la classe et
  # les `data-testid` gardent leur nom : les renommer coûterait trois bancs de
  # tests et ne change rien à ce que l'écran dit.
  #
  # La composition d'un item, elle, a déménagé dans `PaletteAddition` — la modale
  # de création (`CatalogueController`) pose exactement le même geste.
  class NurseryController < BaseController
    LIMIT = 8

    def index
      @design = hub_design_projects.find(params.require(:design_id))
      query = params[:q].to_s.strip
      @species = query.length < 2 ? [] : Plant::Species.matching(query).order(:latin_name).limit(LIMIT)
      # Les variétés qui matchent PLUS celles des espèces trouvées — chercher
      # « pommier » doit montrer ses cultivars, pas seulement l'espèce.
      @varieties = if query.length < 2
        []
      else
        Plant::Variety.where(id: Plant::Variety.matching(query).select(:id))
                      .or(Plant::Variety.where(species_id: @species.map(&:id)))
                      .preload(:species).alphabetical.limit(LIMIT)
      end
      # T8a — « ligne = nom + latin + dispo » : la dispo par variété listée.
      @availability_by_variety = NurseryAvailability.for_varieties(@varieties.to_a, hub: current_hub)
      render partial: "projects/conception_editors/nursery_results", layout: false
    end

    def create
      design = hub_design_projects.find(params.require(:design_id))
      return unless ensure_editor!(design.id)
      variety = params[:variety_id].present? ? Plant::Variety.find(params[:variety_id]) : nil
      species = variety&.species || (params[:species_id].present? ? Plant::Species.find(params[:species_id]) : nil)
      raise ActiveRecord::RecordNotFound unless variety || species

      result = PaletteAddition.new(design: design, user: Current.user, species: species, variety: variety).call
      # #1323 (ISC-1361) — la ligne visée se DÉSIGNE à l'arrivée (`new_id`) :
      # celle qu'on vient d'ajouter, ou celle qui était déjà là — « déjà dans la
      # palette » sans la montrer obligeait à la chercher parmi 189 lignes.
      return redirect_to palette_tab_path(design, result), notice: t("conceptio.editor.palette.nursery.already_there") if result.already_there?

      redirect_to palette_tab_path(design, result), notice: t("conceptio.editor.palette.nursery.added", name: result.item.display_name)
    end

    private

    # Retour à la MÊME vue et au même filtre (`back_q` et non `q` : `q` est la
    # recherche du catalogue ici — même convention que « Préciser la variété »).
    def palette_tab_path(design, result)
      project_conception_editor_path(design, tab: "palette", view: params[:view].presence,
                                     q: params[:back_q].presence,
                                     strata: (Array(params[:strata]) & PaletteItem::STRATA).presence,
                                     new_id: result.recording.id)
    end
  end
end
