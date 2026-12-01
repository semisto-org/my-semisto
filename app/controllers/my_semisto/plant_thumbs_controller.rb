module MySemisto
  # Pouce levé sur une fiche botanique — un geste, une bascule.
  class PlantThumbsController < BaseController
    before_action :require_asbl_member!
    def toggle
      target = resolve_target
      return head :not_found if target.nil?

      ::Plant::Thumb.toggle!(target: target, member: current_member)

      respond_to do |format|
        # Seul le bloc du pouce se rafraîchit : recharger la fiche entière pour un
        # clic d'estime ferait perdre la place, le scroll et la modale ouverte.
        format.turbo_stream do
          render turbo_stream: turbo_stream.replace(
            helpers.dom_id(target, :thumbs),
            partial: "my_semisto/database/thumbs", locals: { target: target.reload }
          )
        end
        format.html { redirect_back fallback_location: target_path(target) }
      end
    end

    private

    # Le paramètre d'URL ne choisit pas une classe Ruby : il sert de CLÉ dans une
    # table close (`Plant::Thumb.target_class`). La liste blanche existait déjà
    # ici, mais elle passait par `constantize` — une garde qu'aucun analyseur ne
    # peut suivre, et qu'un futur refactor pouvait déplacer sans que rien ne
    # rougisse.
    def resolve_target
      ::Plant::Thumb.target_class(params[:target_type])&.find_by(id: params[:target_id])
    end

    def target_path(target)
      case target
      when ::Plant::Variety then my_semisto_path("/database/varieties/#{target.id}")
      else my_semisto_path("/database/species/#{target.id}")
      end
    end
  end
end
