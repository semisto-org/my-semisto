module MySemisto
  # P.2 — transforme le PANIER d'un membre en Nursery::Order (demande de réservation,
  # paiement sur place au retrait — invariant §1). Standard SEUL en v1 (§4 Q2).
  #
  #  - L'acheteur EST le membre (member_id + is_member, §2.1) : nom/email/tél
  #    pré-remplis, éditables.
  #  - Point de retrait unique parmi les sites `is_pickup_point` du RÉSEAU (tous hubs,
  #    consolidation §4 Q5). Le hub de la commande = celui du point de retrait.
  #  - Le stock N'EST PAS réservé ici (invariant §1 : réservation au passage en
  #    préparation, côté app interne). On revalide juste que le lot est encore
  #    servable (site platform) pour ne pas créer une commande absurde.
  #  - Au succès : lignes snapshots + recalculate! + les 2 emails NurserioMailer
  #    (non bloquants) + panier vidé.
  Result = Struct.new(:order, :errors, keyword_init: true) do
    def success? = order.present? && errors.blank?
  end

  class NurseryCheckout
    attr_reader :errors

    def initialize(member:, cart:, params:)
      @member = member
      @cart   = cart
      @params = params
      @errors = []
    end

    # Points de retrait proposables : sites `is_pickup_point` de TOUT le réseau.
    def self.pickup_points
      Nursery::Site.pickup_points.includes(:hub).order(:name).to_a
    end

    def call
      validate!
      return Result.new(order: nil, errors: @errors) if @errors.any?

      order = build_and_save_order
      deliver_emails(order)
      @cart.cart_items.delete_all
      Result.new(order: order, errors: [])
    end

    private

    def t(key, **opts) = I18n.t("my_semisto.nursery.checkout.errors.#{key}", **opts)

    def validate!
      @errors << t(:empty_cart) if @cart.empty?
      @errors << t(:name_required)  if customer_name.blank?
      @errors << t(:email_required) if customer_email.blank?
      @errors << t(:pickup_required) if pickup_site.nil?
      validate_stock! if pickup_site
    end

    # Revalide la disponibilité pour les sites platform (les manual masquent le stock).
    def validate_stock!
      @cart.cart_items.includes(stock_batch: :site).each do |item|
        batch = item.stock_batch
        next if batch.site&.hides_quantities?
        next if batch.available_quantity.to_i >= item.quantity

        @errors << t(:out_of_stock, plant: batch.display_name.to_s, available: batch.available_quantity.to_i)
      end
    end

    def build_and_save_order
      order = nil
      ActiveRecord::Base.transaction do
        order = Nursery::Order.new(
          hub:               pickup_site.hub,
          member:            @member,
          is_member:         true,
          price_level:       "standard",
          status:            "new",
          pickup_site:       pickup_site,
          customer_name:     customer_name,
          customer_email:    customer_email,
          customer_phone:    customer_phone,
          desired_pickup_on: desired_pickup_on,
          notes:             @params[:notes].to_s
        )
        @cart.cart_items.includes(:stock_batch).each do |item|
          order.order_lines.build(stock_batch: item.stock_batch, quantity: item.quantity)
        end
        order.save!
        order.recalculate!
      end
      order
    end

    def deliver_emails(order)
      NurserioMailer.order_received(order).deliver_later
      NurserioMailer.confirmation(order).deliver_later
    end

    def pickup_site
      return @pickup_site if defined?(@pickup_site)

      id = @params[:pickup_site_id]
      @pickup_site = id.present? ? Nursery::Site.pickup_points.find_by(id: id) : nil
    end

    def customer_name  = @params[:customer_name].to_s.strip.presence || @member.name.to_s.strip.presence
    def customer_email = @params[:customer_email].to_s.strip.presence || @member.email.to_s.strip.presence
    def customer_phone = @params[:customer_phone].to_s.strip.presence || @member.phone.to_s.strip

    def desired_pickup_on
      raw = @params[:desired_pickup_on]
      return nil if raw.blank?

      Date.parse(raw.to_s)
    rescue ArgumentError
      nil
    end
  end
end
