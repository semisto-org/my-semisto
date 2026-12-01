module Api
  module V1
    module Administratio
      # Notes de frais kilométriques du hub courant (#372). Même patron que
      # `Api::V1::Administratio::ExpensesController` : namespace dédié (les modèles
      # financiers ne sont pas des recordables, registre ISC-224), hub-scopé,
      # derrière le scope `administratio`.
      #
      # La soumission manuelle n'existe plus nulle part (#749 — les kilomètres se
      # saisissent sur le timesheet, le job du 1er du mois génère la note).
      #
      # Parité interface ↔ API (2026-10-05) — la DÉCISION et le PAIEMENT. Ils
      # avaient été tenus hors API parce qu'ils « engagent une identité » : c'est
      # vrai, et c'est précisément ce que porte le jeton — il EST la personne
      # (`Current.user`), et `ApiToken#scope?` recoupe à chaque requête son droit
      # `administratio`. Les gardes sont donc celles de l'écran, mot pour mot :
      #   • on n'agit que sur une note que l'on VOIT (`MileageClaim.visible_to` :
      #     un admin voit tout, un membre les siennes — sinon 404) ;
      #   • approuver / refuser : `MileageClaim#decidable_by?` (admin du hub, pas sa
      #     propre note sauf hub à admin unique, note encore à valider) ;
      #   • marquer payée : admin du hub, note approuvée ;
      #   • modifier (2026-10-20) : `MileageClaim#editable_by?` — admin du hub, ou
      #     l'auteur tant que la note est à valider ; km et tarif figés dès qu'une
      #     dépense est liée ;
      #   • supprimer : l'auteur tant que la note est à valider, ou un admin du hub
      #     si aucune dépense n'est liée (`MileageClaim#deletable_by?`).
      # Le décideur enregistré est le porteur du jeton, comme à l'écran.
      class MileageClaimsController < BaseController
        MAX_LIMIT = 200
        DEFAULT_LIMIT = 100

        before_action :set_visible_claim, only: %i[update approve reject mark_paid destroy]
        before_action :require_decider!, only: %i[approve reject]
        before_action :require_api_admin!, only: :mark_paid

        def index
          # Comme l'écran : un admin voit toutes les notes du hub, un membre les siennes.
          scope = MileageClaim.visible_to(Current.user, current_hub)
            .with_status(params[:status])
            .recent
            .includes(:user)

          render json: MileageClaimResource.new(scope.offset(offset).limit(limit)).serialize
        end

        def show
          render json: MileageClaimResource.new(MileageClaim.visible_to(Current.user, current_hub).find(params[:id])).serialize
        end

        # PATCH — seules les clés envoyées s'écrivent (`MileageClaimEdit`).
        def update
          return render_error("not_editable", :forbidden) unless @claim.editable_by?(Current.user)

          @claim.update!(MileageClaimEdit.attributes(params, @claim))
          render json: MileageClaimResource.new(@claim).serialize
        end

        def approve
          @claim.approve!(by: Current.user)
          render json: MileageClaimResource.new(@claim).serialize
        end

        def reject
          @claim.reject!(by: Current.user, reason: params[:decision_reason])
          render json: MileageClaimResource.new(@claim).serialize
        end

        # Génère (ou solde) la dépense de remboursement à `paid_on` (défaut : aujourd'hui).
        def mark_paid
          return render_error("not_payable", :unprocessable_content) unless @claim.approved?

          @claim.mark_paid!(on: parsed_paid_on)
          render json: MileageClaimResource.new(@claim).serialize
        end

        def destroy
          return render_error("undeletable", :forbidden) unless @claim.deletable_by?(Current.user)
          @claim.deletion_reason = params[:reason]
          unless @claim.destroy
            return render_error("undeletable", :unprocessable_content, messages: @claim.errors.full_messages)
          end

          head :no_content
        end

        private

        def set_visible_claim
          @claim = MileageClaim.visible_to(Current.user, current_hub).find(params[:id])
        end

        def require_decider!
          return if performed?
          render_error("not_decidable", :forbidden) unless @claim.decidable_by?(Current.user)
        end

        def parsed_paid_on
          Date.parse(params[:paid_on].to_s)
        rescue ArgumentError, TypeError
          Date.current
        end

        def limit
          return DEFAULT_LIMIT if params[:limit].blank?
          params[:limit].to_i.clamp(1, MAX_LIMIT)
        end

        # Pagination par décalage, comme /recordings : itérer offset += limit
        # jusqu'à une page plus courte que limit.
        def offset = [ params[:offset].to_i, 0 ].max
      end
    end
  end
end
