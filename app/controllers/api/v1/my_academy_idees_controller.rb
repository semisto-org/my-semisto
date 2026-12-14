module Api
  module V1
    # v2 : l'onglet « Idées » de l'Academy en React (`/app/academy/idees`), dans le
    # hub courant. Les mêmes lectures que l'écran v1 (`Academio::IdeasController#index`) :
    # la recherche plein texte (titre, notes, catégorie, tags), les filtres catégorie
    # et tag, les idées les plus récemment modifiées d'abord. La garde est celle de la
    # lentille v1 : le scope `academio` d'`Api::V1::Academio::BaseController`, relu à
    # chaque requête. Les gestes passent par les routes qui existent déjà
    # (`POST`, `PATCH` et `DELETE /academio/ideas`, `POST /academio/ideas/{id}/promote`).
    # `nouvelle` et `show` lisent le formulaire d'une idée (noter, modifier) : l'idée
    # d'un autre hub n'existe pas, 404.
    class MyAcademyIdeesController < Academio::BaseController
      def index
        notes = Current.hub.idea_notes
        q = params[:q].to_s.strip
        categories = notes.categories_employees
        tags = notes.tags_employes
        categorie = categories.find { |c| c.casecmp?(params[:category].to_s) }
        tag = tags.find { |t| t == params[:tag].to_s }

        scope = notes
        scope = scope.recherche(q) if q.present?
        scope = scope.de_categorie(categorie) if categorie
        scope = scope.taguees(tag) if tag
        idees = scope.with_rich_text_notes.order(updated_at: :desc).to_a

        render json: AcademyIdeesResource.new(
          AcademyIdeesResource::Page.new(idees: idees, total: notes.count, q: q, categories: categories, tags: tags,
                                         categorie: categorie, tag: tag)
        ).serialize
      end

      def nouvelle
        render json: formulaire(nil)
      end

      def show
        render json: formulaire(Current.hub.idea_notes.find(params[:id]))
      end

      private

      def formulaire(idee)
        notes = Current.hub.idea_notes
        page = AcademyIdeeResource::Page.new(idee: idee, categories: notes.categories_employees, tags: notes.tags_employes)
        AcademyIdeeResource.new(page).serialize
      end
    end
  end
end
