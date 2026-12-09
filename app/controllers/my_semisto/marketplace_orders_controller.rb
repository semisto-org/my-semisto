module MySemisto
  # 2026-10-29 — LA MARKETPLACE DES MEMBRES, étape 3 : les échanges.
  #   index   → « Mes échanges » : ce qu'on me demande (vendeur), ce que j'ai demandé ;
  #   create  → « Je prends » sur une annonce (quantité, mode de paiement, un mot) ;
  #   show    → un échange, avec les gestes de chacun ;
  #   accept / refuse → le vendeur (le stock est réservé à l'accord) ;
  #   receive → l'acheteur, en Semos : « Reçu », le transfert part ;
  #   pay     → l'acheteur, en don : « Reçu », il paie son don à Semisto en ligne ;
  #   cancel  → l'un ou l'autre, avant « Reçu ».
  # Gestes personnels : en prise d'identité, un admin voit mais n'écrit rien.
  class MarketplaceOrdersController < BaseController
    before_action :require_asbl_member!
    before_action :refuse_impersonation, except: %i[index show]
    before_action :set_order, except: %i[index create]

    def index
      return if redirige_vers_react

      orders = MarketplaceOrder.involving(current_member).includes(:buyer, :seller, listing: { photos_attachments: :blob }).newest_first
      @incoming = orders.select { _1.seller?(current_member) }
      @outgoing = orders.select { _1.buyer?(current_member) }
    end

    def show
      return if redirige_vers_react(id: @order.id)

      @payment_pending = @order.donation? && @order.accepted? && params[:paid].present?
    end

    def create
      listing = MarketplaceListing.visible_to(current_member).find_by(id: params[:listing_id])
      return head(:not_found) unless listing

      order = MarketplaceOrder.request!(listing: listing, buyer: current_member, quantity: params[:quantity],
                                        payment_kind: params[:payment_kind], message: params[:message],
                                        starts_on: params[:starts_on], ends_on: params[:ends_on])
      redirect_to my_semisto_path("/marketplace/orders/#{order.id}"), notice: t("marketplace.orders.flash.requested", name: listing.member.display_name)
    rescue MarketplaceOrder::Refused => e
      redirect_to my_semisto_path("/marketplace/#{params[:listing_id]}"), alert: e.message
    end

    def accept = seller_gesture { @order.accept!(note: params[:seller_note]) }
    def refuse = seller_gesture { @order.refuse!(note: params[:seller_note]) }

    def cancel
      act { @order.cancel!(by: current_member) }
    end

    def receive
      return head(:not_found) unless @order.buyer?(current_member)
      act { @order.receive_with_semos! }
    rescue Semos::Ledger::Error => e
      back(alert: e.message.upcase_first)
    end

    def pay
      return head(:not_found) unless @order.buyer?(current_member)
      payment = @order.donation_payment!
      method = params[:method].presence_in(%w[bancontact card]) || "bancontact"
      url = MySemisto::Routing.marketplace_url("/orders/#{@order.id}")
      session = payment.start_checkout!(method: method, success_url: "#{url}?paid=1", cancel_url: url)
      return back(alert: t("marketplace.orders.flash.payment_unavailable")) unless session&.url

      redirect_to session.url, allow_other_host: true
    rescue MarketplaceOrder::Refused => e
      back(alert: e.message)
    end

    private

    def set_order
      @order = MarketplaceOrder.involving(current_member).find_by(id: params[:id])
      head(:not_found) unless @order
    end

    def seller_gesture(&)
      return head(:not_found) unless @order.seller?(current_member)
      act(&)
    end

    def act
      yield
      back(notice: t("marketplace.orders.flash.#{action_name}"))
    rescue MarketplaceOrder::Refused => e
      back(alert: e.message)
    end

    def back(**flash)
      redirect_to my_semisto_path("/marketplace/orders/#{@order.id}"), **flash
    end

    def refuse_impersonation
      redirect_to my_semisto_path("/marketplace/orders"), alert: t("marketplace.impersonation_refused") if impersonating?
    end
  end
end
