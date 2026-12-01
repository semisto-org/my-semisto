module Conception
  # #1323 (ISC-1357→1362) — CRÉER LA FICHE QUI MANQUE, SANS QUITTER LA PALETTE.
  #
  # Le tiroir « Ajouter une espèce ou variété » cherchait le catalogue et, quand
  # il ne trouvait rien, c'était un mur : une ligne « aucun résultat » et aucun
  # geste. Le cas le plus fréquent du terrain — Gaëtan voit une plante, elle n'est
  # pas dans la base — se terminait donc par une information perdue, ou par un
  # aller-retour dans Planto qui fait perdre l'écran de travail et son état.
  #
  # ── LA DÉCISION DE DROITS, PRISE LE 2026-09-19 (ISC-1362) ──────────────────
  #
  # Créer ici exige le RÔLE ÉDITEUR DU DESIGN (`ensure_editor!`), et PAS le grant
  # `planto`. C'est délibéré, et c'est l'inverse de `Planto::SpeciesController`,
  # qui garde son gate (rien ne change côté Planto). Le motif : un stagiaire
  # designer, éditeur du chantier, n'a pas le grant `planto` — le lui demander
  # ici reviendrait à lui interdire de noter une plante qu'il a sous les yeux, et
  # l'information serait perdue pour tout le monde. Ce qui protège le catalogue
  # n'est donc pas un grant mais deux choses qui, elles, tiennent : la validation
  # d'unicité du nom latin (insensible à la casse) qui dédoublonne, et l'`Event`
  # `planto.created` qui porte l'acteur et dit d'où vient la fiche.
  #
  # ── LE CATALOGUE EST GLOBAL, LA PALETTE NE L'EST PAS ───────────────────────
  #
  # `Plant::Species` / `Plant::Variety` / `Plant::Genus` sont `scope_regime :global`
  # (ISC-221, `READ_OPEN_SHELLS`) : une espèce créée depuis un hub sert tous les
  # autres, et c'est voulu. Tout le reste — le design, la palette, le recording
  # composé — reste strictement borné au hub par `hub_design_projects`.
  class CatalogueController < BaseController
    KINDS = %w[species variety].freeze
    SPECIES_LIMIT = 8

    # Le formulaire, chargé DANS la frame `catalogue-modal` (patron maison
    # `modal` + `openOnConnect`, le même que le tiroir « Préciser la variété »).
    def new
      load_context!
      return unless ensure_editor!(@design.id)
      prepare_form
      render partial: "projects/conception_editors/catalogue_form", layout: false
    end

    def create
      load_context!
      return unless ensure_editor!(@design.id)
      record = @kind == "species" ? build_species : build_variety

      if (@existing = duplicate_of(record))
        # 422 DANS la modale, avec la fiche existante proposée : « ça existe
        # déjà — l'ajouter à la palette ? ». Jamais un doublon d'espèce.
        prepare_form(record)
        return render_form(status: :unprocessable_content)
      end

      unless record.save
        prepare_form(record)
        return render_form(status: :unprocessable_content)
      end

      Event.create!(actor: Current.user, target: record, action: "planto.created",
                    details: { from: "palette", design_id: @design.id })
      return chain_to_variety(record) if record.is_a?(Plant::Species) && @then == "variety"

      add_to_palette!(record)
    end

    private

    def load_context!
      @design = hub_design_projects.find(params.require(:design_id))
      @kind = KINDS.include?(params[:kind]) ? params[:kind] : "species"
      @query = params[:q].to_s.strip
      # L'état du tableur voyage AVEC la modale — on revient à la même vue, au
      # même filtre (même mécanique que le tiroir « Préciser la variété »).
      # `back_q` et non `q` : `q` est la recherche du catalogue ici.
      @back = { view: params[:view].presence, q: params[:back_q].presence,
                strata: (Array(params[:strata]) & PaletteItem::STRATA).presence }
      # ISC-1360 — LA CHAÎNE. On voulait une variété, l'espèce manquait aussi :
      # on crée l'espèce d'abord, et l'on REVIENT au cultivar. `then` dit qu'on
      # est dans ce détour, `cultivar` garde ce qu'on avait tapé pour la variété.
      @then = params[:then].presence == "variety" ? "variety" : nil
      @cultivar = params[:cultivar].to_s.strip
    end

    # L'espèce vient d'être créée DANS le détour d'une variété : elle n'entre pas
    # encore dans la palette (c'est le cultivar qui y entrera, avec elle), et la
    # modale enchaîne sur le formulaire de variété, l'espèce déjà en main.
    def chain_to_variety(species)
      @kind = "variety"
      @chained_species = species
      @query = @cultivar
      prepare_form
      render_form
    end

    # Ce que la modale a besoin d'avoir sous la main : le brouillon à rendre,
    # l'espèce déjà choisie s'il y en a une, et les candidates quand elle manque.
    def prepare_form(record = nil)
      if @kind == "species"
        @species = record || Plant::Species.new(
          latin_name: @query,
          plant_type: guessed_plant_type(@query)
        )
        @species.strate ||= Plant::Species.strate_for_plant_type(@species.plant_type)
        @genus_name = params.dig(:species, :genus_name).presence || default_genus_name(@species.latin_name)
      else
        chosen = params[:species_id].presence || params.dig(:variety, :species_id).presence
        @parent_species = @chained_species || (chosen ? Plant::Species.find_by(id: chosen) : nil)
        @variety = record || Plant::Variety.new(latin_name: @query, species: @parent_species)
        @parent_species ||= @variety.species
        # Sans espèce en main, la modale cherche — le cultivar seul ne veut rien
        # dire sans la plante qui le porte.
        @species_query = params[:sq].to_s.strip
        @species_candidates = if @parent_species || @species_query.length < 2
          []
        else
          Plant::Species.matching(@species_query).alphabetical.limit(SPECIES_LIMIT).to_a
        end
      end
    end

    def render_form(status: :ok)
      render turbo_stream: turbo_stream.replace(
        "catalogue-modal", partial: "projects/conception_editors/catalogue_form"
      ), status: status
    end

    def build_species
      attrs = params.require(:species).permit(:latin_name, :common_names_fr, :plant_type, :strate)
      species = Plant::Species.new(attrs)
      species.latin_name = species.latin_name.to_s.strip
      # Le genre se SAISIT : s'il n'existe pas au catalogue, il est créé (le
      # modèle ne valide que l'unicité de son nom latin). Un select fermé
      # obligerait à passer par Planto pour un genre neuf — exactement le
      # détour que cette issue supprime.
      genus_name = params.dig(:species, :genus_name).presence || default_genus_name(species.latin_name)
      species.genus = Plant::Genus.find_or_create_by_latin!(genus_name) if genus_name.present?
      species
    end

    def build_variety
      attrs = params.require(:variety).permit(:latin_name, :common_names_fr, :species_id)
      variety = Plant::Variety.new(attrs)
      variety.latin_name = variety.latin_name.to_s.strip
      variety
    end

    # LE DOUBLON, AVANT L'ÉCRITURE. Pour l'espèce, la validation d'unicité dirait
    # déjà non — mais elle ne dit pas LAQUELLE : on va donc la chercher, pour
    # pouvoir proposer de l'ajouter à la palette. Pour la variété, il n'y a AUCUNE
    # validation d'unicité au modèle (le catalogue legacy en porte, et une
    # contrainte rétroactive casserait des fiches existantes) : la règle « même
    # cultivar sur la même espèce » se tient donc ici, où elle est née.
    def duplicate_of(record)
      return nil if record.latin_name.blank?

      if record.is_a?(Plant::Species)
        Plant::Species.where("LOWER(latin_name) = LOWER(?)", record.latin_name).first
      elsif record.species_id.present?
        Plant::Variety.where(species_id: record.species_id)
                      .where("LOWER(latin_name) = LOWER(?)", record.latin_name).first
      end
    end

    # ISC-1361 — CRÉER, C'EST AUSSI AJOUTER. Le même chemin que le tiroir
    # (`PaletteAddition`), jamais une seconde façon de composer un `PaletteItem`.
    def add_to_palette!(record)
      species = record.is_a?(Plant::Species) ? record : nil
      variety = record.is_a?(Plant::Variety) ? record : nil
      result = PaletteAddition.new(design: @design, user: Current.user, species: species, variety: variety).call
      redirect_to palette_tab_path(new_id: result.recording.id), status: :see_other,
                  notice: t("conceptio.editor.palette.catalogue.created", name: result.item.display_name)
    end

    def palette_tab_path(**extra)
      project_conception_editor_path(@design, tab: "palette", view: @back[:view],
                                     q: @back[:q], strata: @back[:strata], **extra)
    end

    # Le genre se déduit du premier mot du nom latin — « Diospyros kaki » →
    # « Diospyros ». C'est la convention binomiale, pas une devinette.
    def default_genus_name(latin) = latin.to_s.strip.split.first

    # « Défaut déduit du texte si possible, sinon `tree` » : le port le plus
    # fréquent des espèces DÉJÀ au catalogue sous le même genre. Un Prunus de
    # plus est très probablement un arbre, un Ribes de plus un arbuste.
    def guessed_plant_type(latin)
      word = default_genus_name(latin)
      return "tree" if word.blank?

      like = "#{ActiveRecord::Base.sanitize_sql_like(word.downcase)} %"
      counts = Plant::Species.where("LOWER(latin_name) LIKE ?", like)
                             .where(plant_type: Plant::Species::PLANT_TYPES)
                             .group(:plant_type).count
      counts.max_by { |_type, n| n }&.first || "tree"
    end
  end
end
