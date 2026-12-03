module HubSettings
  # LES DÉBOUCHÉS SEMOS DES PÔLES (epic #826 phase 7, D17, D19, D21, D29, D38,
  # ISC-1607), dans Réglages du hub. Admins du hub : ils sont les opérateurs des
  # portefeuilles des pôles (D8).
  #   index         → les débouchés de chaque pôle, et les bons à remettre.
  #   create/update → poser ou retoucher un débouché (prix, plafonds, stock,
  #                   fenêtre de vente, en vente ou non). Un débouché vendu ne se
  #                   supprime pas : on le retire de la vente.
  #   seed_ratified → poser le catalogue ratifié le 2026-09-20 (D29), retiré de
  #                   la vente, à relire avant d'ouvrir.
  #   honor         → le bon a été remis au membre.
  #   cancel        → annuler un bon non remis : l'achat est contre-passé.
  class SemosOutletsController < BaseController
    def index
      @poles = current_hub.poles.order(:position, :id).to_a
      @training_types = current_hub.training_types.order(:name).to_a
      @outlets = current_hub.semos_outlets.includes(:pole).ordered.group_by(&:pole_id)
      @pending = current_hub.semos_redemptions.pending.includes(:member, outlet: :pole).order(:created_at, :id)
      @closed = current_hub.semos_redemptions.where.not(status: "pending").includes(:member, outlet: :pole).recent_first.limit(20)
      @open = SemosPolicy.current_for(current_hub).present?
    end

    def create
      return if unreadable_amount_refused?

      outlet = current_hub.semos_outlets.new(outlet_params.merge(created_by: Current.user))
      outlet.pole = current_hub.poles.find(params.dig(:semos_outlet, :pole_id))
      save_and_return(outlet, "created")
    end

    def update
      outlet = current_hub.semos_outlets.find(params[:id])
      return if unreadable_amount_refused?

      outlet.assign_attributes(outlet_params)
      save_and_return(outlet, "updated")
    end

    def seed_ratified
      created = SemosOutlet.seed_ratified!(current_hub, actor: Current.user)
      redirect_to hub_settings_semos_outlets_path, notice: t("hub_settings.semos_outlets.seeded", count: created.size)
    end

    def honor
      Semos::Purchase.honor!(redemption, actor: Current.user)
      redirect_to hub_settings_semos_outlets_path, notice: t("hub_settings.semos_outlets.honored", code: redemption.code)
    rescue Semos::Ledger::Error => e
      redirect_to hub_settings_semos_outlets_path, alert: e.message.upcase_first
    end

    def cancel
      Semos::Purchase.cancel!(redemption, actor: Current.user)
      redirect_to hub_settings_semos_outlets_path, notice: t("hub_settings.semos_outlets.cancelled", code: redemption.code)
    rescue Semos::Ledger::Error => e
      redirect_to hub_settings_semos_outlets_path, alert: e.message.upcase_first
    end

    private

    # A typed amount that does not read (« 1,555 », « 1e9 », a word) is refused
    # with its message, never saved as nil or as a rounded number.
    def unreadable_amount_refused?
      typed = params.fetch(:semos_outlet, {})
      key = %i[price promo_amount].find { |k| typed[k].present? && semos_cents(typed[k]).nil? }
      return false unless key

      redirect_to hub_settings_semos_outlets_path, alert: t("hub_settings.semos_outlets.not_a_number.#{key}")
      true
    end

    def redemption = @redemption ||= current_hub.semos_redemptions.find(params[:redemption_id])

    def save_and_return(outlet, key)
      if outlet.save
        redirect_to hub_settings_semos_outlets_path(anchor: "debouche-#{outlet.id}"), notice: t("hub_settings.semos_outlets.#{key}")
      else
        redirect_to hub_settings_semos_outlets_path, alert: outlet.errors.full_messages.to_sentence
      end
    end

    # Le prix se saisit en Semos (« 1,5 »), il se range en centi-Semos.
    def outlet_params
      raw = params.require(:semos_outlet).permit(:title, :description, :price, :member_yearly_cap, :pole_wide_cap,
                                                 :stock, :available_from, :available_until, :active, :position,
                                                 :training_type_id, :promo_amount)
      attrs = raw.except(:price, :promo_amount).to_h
      attrs[:price_cents] = semos_cents(raw[:price]) if raw.key?(:price)
      # Le montant du code promo se saisit en euros ; même lecture que le prix.
      attrs[:promo_amount_cents] = semos_cents(raw[:promo_amount]) if raw.key?(:promo_amount)
      attrs[:training_type_id] = attrs[:training_type_id].presence if attrs.key?(:training_type_id)
      %i[member_yearly_cap stock available_from available_until].each { |k| attrs[k] = attrs[k].presence if attrs.key?(k) }
      attrs
    end

    def semos_cents(text) = Semos.cents_from_text(text)
  end
end
