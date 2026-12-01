module MySemisto
  # Commentaires de membres sur une espèce ou une variété.
  #
  # Le type cible est validé contre une liste close (`Plant::Comment::TARGET_TYPES`)
  # avant toute constantisation : un paramètre d'URL ne choisit jamais quelle classe
  # Ruby on instancie.
  class PlantCommentsController < BaseController
    before_action :require_asbl_member!
    def create
      target = resolve_target
      return head :not_found if target.nil?

      comment = ::Plant::Comment.new(target: target, member: current_member,
                                     rich_body: params[:rich_body])
      if comment.save
        redirect_back fallback_location: target_path(target), notice: t("my_semisto.database.comment_added")
      else
        redirect_back fallback_location: target_path(target), alert: comment.errors.full_messages.to_sentence
      end
    end

    def destroy
      comment = ::Plant::Comment.find(params[:id])
      return head :forbidden unless comment.deletable_by?(current_member)

      target = comment.target
      comment.destroy
      redirect_back fallback_location: target_path(target)
    end

    private

    # Le paramètre d'URL ne choisit pas une classe Ruby : il sert de CLÉ dans une
    # table close (`Plant::Comment.target_class`). La liste blanche existait déjà
    # ici, mais elle passait par `constantize` — une garde qu'aucun analyseur ne
    # peut suivre, et qu'un futur refactor pouvait déplacer sans que rien ne
    # rougisse.
    def resolve_target
      ::Plant::Comment.target_class(params[:target_type])&.find_by(id: params[:target_id])
    end

    def target_path(target)
      case target
      when ::Plant::Variety then my_semisto_path("/database/varieties/#{target.id}")
      else my_semisto_path("/database/species/#{target.id}")
      end
    end
  end
end
