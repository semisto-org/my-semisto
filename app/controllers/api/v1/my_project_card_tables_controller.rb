module Api
  module V1
    # v2 : le tableau de cartes d'un projet (`TableauDeCartesDuProjet`), par la
    # même porte que l'onglet Tâches : le projet se résout dans SON hub, qui doit
    # être l'un des miens, puis dans `Project.openable_by` de ce hub. Un tableau,
    # une colonne ou une carte hors de l'outil du projet, à la corbeille, ou un
    # projet qu'on ne peut pas ouvrir : 404.
    #
    # Les gestes passent par les portes existantes, avec le hub du projet en
    # X-Hub-Id : colonnes et cartes (`/card_tables/:id/columns`,
    # `/card_columns/:id`, `/cards/:id`), déplacer (`PATCH /recordings/:id/column`),
    # sous-tâches, fil et suivi (la spine). Seul le repli d'une colonne, état
    # personnel de l'écran, a sa porte ici.
    class MyProjectCardTablesController < BaseController
      before_action -> { require_scope!(:projecto) }

      def show
        dans_le_projet { |page| render json: { project_card_table: page.tableau(params[:id]) } }
      end

      def column
        dans_le_projet { |page| render json: { project_card_column: page.colonne(params[:id]) } }
      end

      def card
        dans_le_projet do |page|
          resultat = page.carte(params[:id])
          noter_la_visite(resultat[:carte][:id])
          render json: { project_card: resultat }
        end
      end

      # POST /my/projects/:project_id/card_columns/:id/collapse : replier ou
      # déployer SA vue d'une colonne de travail (v1 `card_columns#collapse`).
      def collapse
        dans_le_projet do |page|
          next render_error("read_only_project", :forbidden) unless page.projet.writable_by?(Current.user)

          col = Recording.where(bucket_id: page.projet.id, recordable_type: "CardColumn").active.find(params[:id])
          next render_error("column_locked", :forbidden, setting: "collapse") unless col.recordable.collapsible?

          col.toggle_collapse!(Current.user)
          render json: { collapsed: col.collapsed_by?(Current.user) }
        end
      end

      private

      def noter_la_visite(id)
        RecordingVisit.touch_visit(user: Current.user, recording: Recording.find(id))
      rescue StandardError
        nil
      end

      def dans_le_projet
        projet = Project.find(params[:project_id])
        hub = Current.user.memberships.find_by(hub_id: projet.hub_id)&.hub
        raise ActiveRecord::RecordNotFound unless hub

        Current.set(hub: hub) do
          next render_error("insufficient_scope", :forbidden, required: "projecto") unless @current_api_token.scope?(:projecto, hub)

          ouvert = Project.openable_by(Current.user, hub).where(is_template: false).find(projet.id)
          yield TableauDeCartesDuProjet.new(Current.user, ouvert, hub)
        end
      end
    end
  end
end
