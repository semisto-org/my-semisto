module Api
  module V1
    # ISC-438 — l'adhésion ASBL par l'API : cotisations datées, assemblées
    # générales, demandes de statut effectif. Tout l'épic #355 avait été livré
    # SANS surface — la campagne de cotisation 2026 a dû passer par des scripts
    # runner ; celle de 2027 pourra passer par ici. Marquer payé passe par
    # MembershipFee#mark_paid! — le même geste que le webhook.
    class AsblController < BaseController
      before_action { require_api_admin! }

      def fees
        scope = MembershipFee.where(hub: Current.hub).order(starts_on: :desc)
        scope = scope.where(status: params[:status]) if params[:status].present?
        scope = scope.where(member_enrollment_id: params[:member_enrollment_id]) if params[:member_enrollment_id].present?
        fees = scope.offset(params[:offset].to_i).limit(100).includes(member_enrollment: :member)
        render json: { fees: fees.map { |f| serialize_fee(f) } }
      end

      def mark_fee_paid
        fee = MembershipFee.where(hub: Current.hub).find(params[:id])
        fee.mark_paid!(source: params[:source])
        render json: { fee: serialize_fee(fee.reload) }
      end

      def rates
        rates = MembershipFeeRate.where(hub: Current.hub).order(valid_from: :desc)
        render json: { rates: rates.map { |r|
          { id: r.id, membership_type: r.membership_type, amount_cents: r.amount_cents,
            valid_from: r.valid_from, valid_until: r.valid_until }
        } }
      end

      def assemblies
        assemblies = GeneralAssembly.where(hub: Current.hub).order(held_on: :desc)
        render json: { assemblies: assemblies.map { |a|
          { id: a.id, held_on: a.held_on, title: a.title, notes: a.notes }
        } }
      end

      def full_member_requests
        scope = FullMemberRequest.where(hub: Current.hub).order(created_at: :desc)
        scope = scope.where(status: params[:status]) if params[:status].present?
        render json: { full_member_requests: scope.includes(member_enrollment: :member).map { |r|
          { id: r.id, status: r.status, motivation: r.motivation, decided_on: r.decided_on,
            member_enrollment_id: r.member_enrollment_id,
            member: r.member_enrollment&.member&.name }
        } }
      end

      private

      def serialize_fee(fee)
        {
          id: fee.id, status: fee.status, amount_cents: fee.amount_cents,
          starts_on: fee.starts_on, ends_on: fee.ends_on, source: fee.source,
          paid_at: fee.paid_at, member_enrollment_id: fee.member_enrollment_id,
          member: fee.member_enrollment&.member&.name
        }
      end
    end
  end
end
