module Api
  module V1
    # v2 : l'onglet « Idées » de l'Academy en React (`/app/academy/ideas`), dans le
    # hub courant. Les mêmes lectures que l'écran v1 (`Academio::IdeasController#index`) :
    # la recherche plein texte (titre, notes, catégorie, tags), les filtres catégorie
    # et tag, les idées les plus récemment modifiées d'abord. La garde est celle de la
    # lentille v1 : le scope `academio` d'`Api::V1::Academio::BaseController`, relu à
    # chaque requête. Les gestes passent par les routes qui existent déjà
    # (`POST`, `PATCH` et `DELETE /academio/ideas`, `POST /academio/ideas/{id}/promote`).
    # `news_item` et `show` lisent le formulaire d'une idée (noter, modifier) : l'idée
    # d'un autre hub n'existe pas, 404.
    class MyAcademyIdeasController < Academio::BaseController
      def index
        notes = Current.hub.idea_notes
        q = params[:q].to_s.strip
        categories = notes.categories_employees
        tags = notes.tags_employes
        category = categories.find { |c| c.casecmp?(params[:category].to_s) }
        tag = tags.find { |t| t == params[:tag].to_s }

        scope = notes
        scope = scope.search_query(q) if q.present?
        scope = scope.in_category(category) if category
        scope = scope.taguees(tag) if tag
        ideas = scope.with_rich_text_notes.order(updated_at: :desc).to_a

        render json: AcademyIdeasResource.new(
          AcademyIdeasResource::Page.new(ideas: ideas, total: notes.count, q: q, categories: categories, tags: tags,
                                         category: category, tag: tag)
        ).serialize
      end

      def news_item
        render json: form(nil)
      end

      def show
        render json: form(Current.hub.idea_notes.find(params[:id]))
      end

      private

      def form(idea)
        notes = Current.hub.idea_notes
        page = AcademyIdeaResource::Page.new(idea: idea, categories: notes.categories_employees, tags: notes.tags_employes)
        AcademyIdeaResource.new(page).serialize
      end
    end
  end
end
