module Api
  module V1
    # API Semos (epic #826, ISC-1600) — les RÈGLES du hub, datées : ce que le
    # guide des Semos montre à chaque membre (chapitres et journal des
    # changements). Lecture seule, pour tout jeton du hub : une règle se ratifie
    # puis s'ouvre par `bin/rails semos:ouvrir`, et ne se corrige jamais — on en
    # pose une nouvelle à une date annoncée.
    class SemosPoliciesController < Api::V1::BaseController
      def index
        policies = SemosPolicy.where(hub_id: current_hub.id).chronological.to_a
        current = SemosPolicy.current_for(current_hub)
        render json: { semos_policies: policies.map { policy_json(_1, current) },
                       current_id: current&.id, charter_version: SemosCharter::VERSION }
      end

      def show
        policy = SemosPolicy.where(hub_id: current_hub.id).find(params[:id])
        render json: { semos_policy: policy_json(policy, SemosPolicy.current_for(current_hub)) }
      end

      private

      def policy_json(policy, current)
        { id: policy.id, effective_from: policy.effective_from,
          status: policy == current ? "current" : (policy.effective_from > Date.current ? "upcoming" : "past"),
          demurrage_rate_bp: policy.demurrage_rate_bp, invoice_fee_rate_bp: policy.invoice_fee_rate_bp,
          supplies_fee_rate_bp: policy.supplies_fee_rate_bp, client_share_rate_bp: policy.client_share_rate_bp,
          initial_credit_cents: policy.initial_credit_cents, member_floor_cents: policy.member_floor_cents,
          reference_hourly_rate_cents: policy.reference_hourly_rate_cents,
          history_spread_months: policy.history_spread_months, note: policy.note }
      end
    end
  end
end
