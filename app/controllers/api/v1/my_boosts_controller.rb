module Api
  module V1
    # v2 : « Mes boosts » (`MesBoosts`), d'après la v1 `/boosts` (ISC-188,
    # #1040) : les boosts que d'autres ont donnés sur ce que j'ai créé dans le
    # hub courant, une journée puis une carte par élément boosté. Le calcul est
    # celui de l'écran v1, écrit une fois dans `MesBoosts`. Et le réglage
    # « toutes les 3 h » (ISC-189) : jamais en temps réel, au plus un avis par
    # fenêtre de trois heures.
    class MyBoostsController < BaseController
      before_action -> { require_scope!(:projecto) }

      def show
        render json: {
          my_boosts: {
            notify: Current.user.boost_notifications?,
            days: MesBoosts.jours(Current.user, Current.hub).map do |date, cards|
              { date: date, label: I18n.l(date, format: :long), cards: cards.map { |boosts| carte(boosts) } }
            end
          }
        }
      end

      # PATCH /my/boosts/notifications {enabled: true|false}
      def notifications
        # Strict : un oui ou un non, rien d'autre (« peut-être » serait lu comme vrai).
        enabled = { true => true, false => false, "true" => true, "false" => false }[params[:enabled]]
        return render_error("invalid", :unprocessable_content, field: "enabled") if enabled.nil?

        enabled ? Current.user.enable_boost_notifications! : Current.user.disable_boost_notifications!
        render json: { my_boosts_notifications: { enabled: Current.user.boost_notifications? } }
      end

      private

      def aides = ApplicationController.helpers
      def chemins = (@chemins ||= MesBoosts::Chemins.new)

      def carte(boosts)
        target = boosts.first.boostable
        {
          key: "#{boosts.first.boostable_type}-#{boosts.first.boostable_id}",
          type_label: aides.boostable_type_label(target),
          title: aides.boostable_title(target),
          excerpt: aides.boostable_excerpt(target),
          lien: lien(target),
          boosts: boosts.map do |b|
            { id: b.id, content: b.content, booster: { id: b.booster_id, name: b.booster&.full_name }, created_at: b.created_at }
          end
        }
      end

      # Un message, un document, un fichier, un lien cloud ou une tâche s'ouvrent
      # dans leur page React ; le reste au chemin de l'écran v1 (le hub de la
      # session est celui des boosts). Un élément à la corbeille n'a pas de lien.
      def lien(target)
        path = chemins.boostable_path(target)
        return nil unless path

        app = target.is_a?(Recording) ? LienV2.app_path(target) : nil
        app ? { app: app } : { v1: path }
      end
    end
  end
end
