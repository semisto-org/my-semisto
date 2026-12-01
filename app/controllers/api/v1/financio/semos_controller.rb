module Api
  module V1
    module Financio
      # API Semos (epic #826, ISC-1600) — Finances › Semos, le tableau de bord du
      # groupe de pilotage, mêmes chiffres que l'écran (`Financio::SemosBoard`).
      # Des TOTAUX seulement, jamais un solde individuel (D13). Scope `financio`.
      class SemosController < BaseController
        def show
          board = ::Financio::SemosBoard.new(current_hub)
          render json: { semos: board.open? ? board_json(board) : { open: false } }
        end

        private

        def board_json(board)
          history = board.history
          { open: true, opened_on: board.opened_on, policy_id: board.policy&.id,
            circulation_cents: board.circulation_cents, community_pot_cents: board.pot_cents,
            active_wallets: board.active_wallets, wallets_at_floor: board.at_floor,
            chain_ok: board.chain.ok?, target_ratio: ::Financio::SemosBoard::TARGET_RATIO,
            totals: board.totals.transform_keys { |key| key == :ratio ? :ratio : :"#{key}_cents" },
            months: board.months.map { month_json(_1) },
            history: history && { cutoff_on: history.cutoff_on, first_month: history.first_month,
                                  spread_months: history.spread_months, hours_cents: history.hours_cents,
                                  people: history.people, with_wallet: history.with_wallet,
                                  granted_cents: history.granted_cents, left_cents: history.left_cents,
                                  monthly_cents: history.monthly_cents } }
        end

        def month_json(month)
          { month: month.month.strftime("%Y-%m"), created_cents: month.created_cents,
            created_by_kind: month.created_by_kind, exchanged_cents: month.exchanged_cents,
            melted_cents: month.melted_cents, absorbed_cents: month.absorbed_cents,
            absorbed_by_pole: month.absorbed_by_pole.map { |pole, cents| { pole_id: pole&.id, pole: pole&.label, cents: cents } },
            honored_cents: month.honored_cents, ratio: month.ratio }
        end
      end
    end
  end
end
