module MySemisto
  # Palettes végétales du membre : créer, composer, partager.
  #
  # Toutes les actions passent par `authorize_palette!`, qui charge la palette dans
  # l'ensemble ACCESSIBLE (les miennes + celles qu'on m'a partagées) : une palette
  # d'un autre membre n'est pas « interdite », elle n'existe pas — 404, jamais 403,
  # pour ne pas révéler qu'elle existe.
  class PalettesController < BaseController
    before_action :require_asbl_member!
    before_action :authorize_palette!, except: %i[index create]

    def index
      @palettes = ::Plant::Palette.accessible_by(current_member)
                                  .includes(:member, entries: :species).recent
    end

    def show
      @entries = @palette.entries.includes(:variety, species: :genus)
      @breakdown = @palette.strata_breakdown
      @shares = @palette.shares.includes(:member)
      @analysis = @palette.analysis
      @available = available_batches_for(@palette)
    end

    def create
      palette = current_member.plant_palettes.new(name: params.require(:plant_palette).permit(:name)[:name])
      if palette.save
        redirect_to my_semisto_path("/database/palettes/#{palette.id}"), notice: t("my_semisto.database.palette_created")
      else
        redirect_back fallback_location: my_semisto_path("/database/palettes"),
                      alert: palette.errors.full_messages.to_sentence
      end
    end

    def update
      @palette.update(params.require(:plant_palette).permit(:name))
      redirect_to my_semisto_path("/database/palettes/#{@palette.id}")
    end

    # Seul le propriétaire supprime : un collaborateur qui s'en va ne doit pas
    # emporter le travail commun.
    def destroy
      return head :forbidden unless @palette.owner?(current_member)

      @palette.destroy
      redirect_to my_semisto_path("/database/palettes"), notice: t("my_semisto.database.palette_deleted")
    end

    # Ajoute une espèce, ou un CULTIVAR quand `variety_id` est fourni : on ne
    # plante pas « Malus domestica », on plante « Belle de Boskoop ».
    def add_species
      variety = params[:variety_id].present? ? ::Plant::Variety.find(params[:variety_id]) : nil
      species = variety&.species || ::Plant::Species.find(params.require(:species_id))
      @palette.add_species(species, added_by: current_member, variety: variety)
      @palette.touch

      respond_to do |format|
        format.turbo_stream { render_palette_feedback(species, variety) }
        format.html do
          redirect_back fallback_location: my_semisto_path("/database"),
                        notice: t("my_semisto.database.species_added", name: variety&.latin_name || species.latin_name)
        end
      end
    end

    def remove_species
      entry = @palette.entries.find(params[:entry_id])
      entry.destroy
      redirect_back fallback_location: my_semisto_path("/database/palettes/#{@palette.id}")
    end

    # Quantité et note du concepteur — « 3 exemplaires, bord nord, à 4 m du
    # pommier » est ce qui fait d'une liste un plan. La colonne `note` existait
    # depuis l'origine sans jamais être rendue.
    def update_entry
      entry = @palette.entries.find(params[:entry_id])
      entry.update(params.require(:plant_palette_entry).permit(:quantity, :note))
      redirect_to palette_path_for(@palette)
    end

    # De la palette au panier : concevoir et se procurer les plants sont le même
    # mouvement. On n'ajoute que ce qui EXISTE en stock, et on dit ce qui manque.
    def to_cart
      cart = ::Nursery::Cart.for(current_member)
      added = available_batches_for(@palette).filter_map do |entry_id, batch|
        entry = @palette.entries.find_by(id: entry_id)
        next if entry.nil?

        cart.add(batch, [ entry.quantity.to_i, batch.available_quantity.to_i ].min.clamp(1, 200))
        entry.display_name
      end

      return redirect_to palette_path_for(@palette), alert: t("my_semisto.database.cart_none") if added.empty?

      redirect_to my_semisto_path("/nursery/cart"), notice: t("my_semisto.database.cart_added", names: added.join(", "))
    end

    # Le partage se fait par ADRESSE EMAIL, jamais depuis une liste de membres :
    # dérouler l'annuaire complet du portail pour partager une palette exposerait
    # qui est membre à qui ne devrait pas le savoir. On accepte plusieurs adresses
    # d'un coup (virgule, point-virgule, espace ou retour à la ligne).
    def share
      emails = params[:emails].to_s.split(/[,;\s]+/).map { |e| e.strip.downcase }.reject(&:blank?).uniq
      return redirect_to palette_path_for(@palette), alert: t("my_semisto.database.share_no_email") if emails.empty?

      shared, unknown = [], []
      emails.each do |email|
        member = Member.find_by_any_email(email)
        # Un membre sans adhésion n'a pas accès au portail : lui « partager » une
        # palette qu'il ne pourra jamais ouvrir serait un faux succès.
        if member.nil? || !member.asbl_member?
          unknown << email
        elsif member.id == @palette.member_id
          next
        else
          @palette.shares.find_or_create_by!(member_id: member.id) { |s| s.shared_by = current_member }
          shared << (member.name.presence || email)
        end
      end

      redirect_to palette_path_for(@palette), **share_feedback(shared, unknown)
    end

    def unshare
      @palette.shares.find(params[:share_id]).destroy
      redirect_to my_semisto_path("/database/palettes/#{@palette.id}")
    end

    private

    def palette_path_for(palette) = my_semisto_path("/database/palettes/#{palette.id}")

    # On dit ce qui a marché ET ce qui n'a pas marché : un partage silencieusement
    # perdu se découvre des semaines plus tard, quand la palette manque à l'autre.
    def share_feedback(shared, unknown)
      return { alert: t("my_semisto.database.share_unknown", emails: unknown.join(", ")) } if shared.empty? && unknown.any?
      return { alert: t("my_semisto.database.share_no_email") } if shared.empty?

      notice = t("my_semisto.database.shared_with", name: shared.join(", "))
      notice += " " + t("my_semisto.database.share_unknown", emails: unknown.join(", ")) if unknown.any?
      { notice: notice }
    end

    def authorize_palette!
      @palette = ::Plant::Palette.accessible_by(current_member).find(params[:id])
    end

    # Retour discret après un ajout depuis la recherche : le bouton de la ligne
    # devient « dans la palette », sans quitter la liste des résultats.
    def render_palette_feedback(species, variety = nil)
      target = variety ? "variety-palette-#{variety.id}" : "species-palette-#{species.id}"
      render turbo_stream: turbo_stream.replace(
        target,
        partial: "my_semisto/database/palette_button",
        locals: { species: species, variety: variety,
                  palettes: ::Plant::Palette.accessible_by(current_member).recent }
      )
    end

    # Le lot de pépinière disponible pour chaque entrée : le cultivar exact quand
    # la palette en nomme un, sinon n'importe quel lot de l'espèce. Un lot épuisé
    # ou réservé ne compte pas — proposer d'ajouter au panier ce qui n'existe pas
    # serait une fausse promesse.
    def available_batches_for(palette)
      entries = palette.entries.to_a
      return {} if entries.empty?

      batches = ::Nursery::StockBatch.where(species_id: entries.map(&:species_id), status: "available")
                                     .where(deleted_at: nil).where("available_quantity > 0")
                                     .order(available_quantity: :desc)

      entries.filter_map do |entry|
        batch = batches.detect { |b| b.variety_id == entry.variety_id && b.species_id == entry.species_id } ||
                (entry.variety_id.nil? && batches.detect { |b| b.species_id == entry.species_id })
        [ entry.id, batch ] if batch
      end.to_h
    end
  end
end
