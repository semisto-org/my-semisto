module Academio
  # Academy (2026-10-07) — les CODES PROMO des inscriptions, réglage du hub
  # (Academy › Réglages › Codes promo). Grant-gated (interface_key academio) et
  # hub-scopé via `current_hub.promo_codes` (ISC-204). On crée un code, on l'active
  # pour une ou plusieurs activités ; la personne le tape au formulaire public.
  class PromoCodesController < InterfaceController
    self.interface_key = "academio"

    def index
      # La liste et « Nouveau code » (`?nouveau=1`) sont en React (`/app/academy/reglages/codes-promo`).
      return if redirige_vers_react

      @promo_codes = current_hub.promo_codes.includes(:activities).order(active: :desc, created_at: :desc)
      @uses = Participant.where(promo_code_id: @promo_codes.map(&:id)).where.not(status: "cancelled")
                         .group(:promo_code_id).count
      @promo_code = current_hub.promo_codes.new(discount_kind: "price")
      @activities = academy_activities
    end

    def create
      @promo_code = current_hub.promo_codes.new(promo_params)
      if @promo_code.save
        redirect_to academio_promo_codes_path, notice: t("flash.promo_codes.created", code: @promo_code.code)
      else
        redirect_to academio_promo_codes_path, alert: @promo_code.errors.full_messages.to_sentence
      end
    end

    def edit
      @promo_code = current_hub.promo_codes.find(params[:id])
      return if redirige_vers_react(id: @promo_code.id) # la fiche d'un code, avec sa suppression, est en React
      @activities = academy_activities
      @uses_count = @promo_code.uses_count
    end

    def update
      @promo_code = current_hub.promo_codes.find(params[:id])
      if @promo_code.update(promo_params)
        redirect_to academio_promo_codes_path, notice: t("flash.promo_codes.updated", code: @promo_code.code)
      else
        redirect_to edit_academio_promo_code_path(@promo_code), alert: @promo_code.errors.full_messages.to_sentence
      end
    end

    # Un code déjà utilisé ne se supprime pas (les inscriptions le citent) : on
    # le désactive. L'écran ne propose la suppression qu'aux codes jamais servis.
    def destroy
      promo_code = current_hub.promo_codes.find(params[:id])
      if promo_code.destroy
        redirect_to academio_promo_codes_path, notice: t("flash.promo_codes.deleted", code: promo_code.code)
      else
        redirect_to edit_academio_promo_code_path(promo_code), alert: t("academio.promo_codes.used_cannot_delete")
      end
    end

    private

    def academy_activities
      current_hub.projects.active.where(kind: "academy", is_template: false).order(:name)
    end

    # L'écran saisit le montant dans le champ de SON type (montant retiré ou prix
    # final) ; le modèle n'en garde qu'un, `amount_cents`.
    def promo_params
      raw = params.require(:promo_code)
      permitted = raw.permit(*PromoCode::EDITABLE_ATTRIBUTES)
      case permitted[:discount_kind]
      when "amount" then permitted[:amount_euros] = raw[:amount_off_euros] if raw.key?(:amount_off_euros)
      when "price"  then permitted[:amount_euros] = raw[:target_price_euros] if raw.key?(:target_price_euros)
      end
      ids = Array(permitted[:activity_ids]).compact_blank
      permitted[:activity_ids] = academy_activities.where(id: ids).pluck(:id) if permitted.key?(:activity_ids)
      permitted
    end
  end
end
