module Api
  module V1
    module HubSettings
      # La RÈGLE DE CONTRIBUTION d'un pôle au pot commun (2026-10-07), en
      # écriture — le miroir de `::HubSettings::PoleContributionRulesController`.
      # La lecture voyage avec `GET /poles` (`contribution_rules`).
      class PoleContributionRulesController < BaseController
        def create
          pole = current_hub.poles.find(params[:pole_id])
          rule = current_hub.contribution_rules.new(attrs(:contribution_rule, :rate_percent, :effective_from)
                                                      .merge(pole: pole, created_by: Current.user))
          if rule.save
            render json: { contribution_rule: self.class.rule_json(rule) }, status: :created
          else
            render_error("invalid", :unprocessable_content, messages: rule.errors.full_messages)
          end
        end

        def destroy
          rule = current_hub.contribution_rules.where(pole_id: params[:pole_id]).find(params[:id])
          if rule.destroy
            head :no_content
          else
            render_error("rule_in_use", :unprocessable_content)
          end
        end

        def self.rule_json(rule)
          { id: rule.id, pole_id: rule.pole_id, base: rule.base, rate_percent: rule.rate_percent,
            pole_rate_percent: rule.pole_rate_percent, effective_from: rule.effective_from }
        end
      end
    end
  end
end
