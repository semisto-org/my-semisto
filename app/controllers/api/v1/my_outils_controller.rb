module Api
  module V1
    # v2 : « Outils d'équipe » en React (`/app/outils`), ce que rendait
    # `TeamToolsController#index` (retiré) : une tuile par outil dont toute
    # l'équipe se sert, sans droit d'app à porter. Le premier : les Sondages,
    # avec le nombre de sondages ouverts du hub courant. Même porte que les
    # sondages : un membre du hub courant (jeton : scope `projecto`).
    class MyOutilsController < BaseController
      before_action -> { require_scope!(:projecto) }

      def index
        open_polls = Current.hub.polls.open_now.count
        render json: { outils: {
          title: I18n.t("team_tools.title"),
          subtitle: I18n.t("team_tools.subtitle"),
          tools: [
            { key: "polls", title: I18n.t("polls.title"), description: I18n.t("team_tools.polls.description"), href: "/app/outils/sondages",
              badge: open_polls.positive? ? I18n.t("team_tools.polls.open", count: open_polls) : nil }
          ]
        } }
      end
    end
  end
end
