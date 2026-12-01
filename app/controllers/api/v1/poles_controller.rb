module Api
  module V1
    # Les PÔLES du hub, en lecture. `pole_id` se lisait sur un projet, une
    # recette, une dépense — et s'écrit désormais sur un projet — mais aucune
    # porte ne disait quel id est quel pôle : rattacher Food Forest Heroes à
    # « In Situ » (Michael, 2026-09-30) était impossible par l'API tant qu'aucun
    # projet n'y était déjà. `canonical_key` est la clé stable (la couleur et le
    # filtre du calendrier la lisent) ; `label` est le nom affiché, renommable.
    class PolesController < BaseController
      before_action { require_scope!(:projecto) }

      def index
        poles = current_hub.poles.order(:position, :id)
        # 2026-10-07 — les règles de contribution au pot commun, la plus récente d'abord.
        rules = current_hub.contribution_rules.order(effective_from: :desc).group_by(&:pole_id)
        render json: { poles: poles.map { |p|
          { id: p.id, canonical_key: p.canonical_key, label: p.label, enabled: p.enabled,
            contribution_rules: Array(rules[p.id]).map { |r| HubSettings::PoleContributionRulesController.rule_json(r) } }
        } }
      end
    end
  end
end
