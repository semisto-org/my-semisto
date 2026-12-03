module Api
  module V1
    module Administratio
      # Parité interface ↔ API (2026-10-05) — le BARÈME des cotisations du hub
      # (Epic #355, P2), comme l'écran Administratio › Barème : ajouter une période
      # tarifaire (typiquement future), en retirer une. La garde « une période
      # commencée ne se supprime pas » vit dans le MODÈLE (before_destroy) ; la
      # structure est validée dans le hub par le modèle (ISC-204). La lecture
      # existe déjà à `GET /asbl/rates`. Montant en CENTS (`amount_cents`), ou en
      # euros (`amount_euros`) comme le formulaire.
      #
      # A17 : ajouter ou retirer une période fixe ce que paieront tous les
      # membres : admins du hub (v1 et v2). Un montant illisible est refusé
      # (422 `invalid_amount`), jamais enregistré à 0 €.
      class MembershipFeeRatesController < BaseController
        before_action :require_api_admin!

        def create
          cents = amount_cents
          return render_error("invalid_amount", :unprocessable_content, field: "amount", messages: [ I18n.t("administratio.membership_fee_rates.montant_illisible") ]) if cents.nil?

          rate = current_hub.membership_fee_rates.create!(rate_params.merge(amount_cents: cents))
          render json: { rate: serialize(rate) }, status: :created
        end

        def destroy
          rate = current_hub.membership_fee_rates.find(params[:id])
          return head :no_content if rate.destroy

          render_error("undeletable", :unprocessable_content, messages: rate.errors.full_messages)
        end

        private

        def rate_params
          params.permit(:membership_type, :valid_from, :valid_until, :structure_id)
        end

        # Les cents (un entier) ou les euros comme au clavier (« 20 », « 20,50 ») ;
        # nil quand rien ne se lit.
        def amount_cents
          brut = params[:amount_cents]
          return (Integer(brut.to_s, 10) rescue nil) if brut.present?
          ::MontantSaisi.cents(params[:amount_euros])
        end

        def serialize(rate)
          { id: rate.id, membership_type: rate.membership_type, amount_cents: rate.amount_cents,
            valid_from: rate.valid_from, valid_until: rate.valid_until, structure_id: rate.structure_id }
        end
      end
    end
  end
end
