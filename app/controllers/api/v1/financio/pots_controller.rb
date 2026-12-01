module Api
  module V1
    module Financio
      # LES POTS (2026-10-07) — pot commun de Semisto et pot de chaque pôle, lus
      # comme la somme des clôtures de bilan (`ContributionPots`), les mêmes
      # chiffres que Finances › Qui fait vivre quoi. Scope `financio`.
      # `from` / `to` (dates, facultatives) bornent par date de clôture.
      class PotsController < Api::V1::BaseController
        before_action { require_scope!(:financio) }

        def show
          from = parse_date(params[:from])
          to = parse_date(params[:to])
          range = (from || to) ? ((from || Date.new(2000, 1, 1))..(to || Date.current)) : nil
          render json: { pots: ContributionPots.new(current_hub, range: range).to_h }
        end

        private

        def parse_date(value)
          value.present? ? Date.iso8601(value.to_s) : nil
        rescue Date::Error
          nil
        end
      end
    end
  end
end
