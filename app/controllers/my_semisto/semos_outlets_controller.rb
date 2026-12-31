module MySemisto
  # Semos, phase 7 (epic #826, D17, D21, P33, P50, ISC-1607) : dépenser ses
  # Semos auprès des pôles.
  #
  # 2026-11-03 (Michael) : « maintenant qu'on a la marketplace, c'est là qu'on
  # y trouve les débouchés proposés par les pôles ». Les débouchés vivent donc
  # dans la marketplace, sous « Proposé par Semisto » :
  #   index → l'ancienne page « Dépenser mes Semos » renvoie vers la
  #           marketplace, filtrée sur « Proposé par Semisto » (avec les bons) ;
  #   show  → un débouché, comme une annonce : ce qu'il donne, le plafond et le
  #           stock qui restent, le formulaire d'achat et les bons du membre ;
  #   buy   → acheter, après confirmation explicite (P33) : l'écriture part
  #           tout de suite, le bon est à présenter au pôle. La logique d'achat
  #           (plafond, stock, plancher, verrou) reste toute dans
  #           Semos::Purchase, inchangée.
  #
  # Dépenser est un geste personnel : en prise d'identité (P50), un admin voit
  # la page mais ne peut pas acheter à la place du membre.
  class SemosOutletsController < BaseController
    before_action :require_asbl_member!
    before_action :load_context

    def index
      redirect_to my_semisto_path("/marketplace?filter=semisto")
    end

    def show
      @outlet = visible_outlets.includes(:pole, :training_type).find_by(id: params[:id])
      return head(:not_found) unless @outlet
      @redemptions = current_member.semos_redemptions.where(outlet: @outlet).includes(:promo_codes, outlet: %i[pole training_type]).recent_first.limit(30)
      return head(:not_found) unless @outlet.on_sale? || @redemptions.any?
      return if redirige_vers_react(id: @outlet.id)

      return unless @wallet
      @balance_cents = @wallet.balance_cents
      @spendable_cents = [ @balance_cents - @wallet.floor_cents.to_i, 0 ].max
    end

    def buy
      return redirect_to(my_semisto_semos_path) unless @wallet
      outlet = SemosOutlet.where(hub_id: @wallet.hub_id).find(params[:id])
      return redirect_to(outlet_page(outlet), alert: t("my_semisto.semos_outlets.impersonation_refused")) if impersonating?
      unless params[:confirm] == "1"
        return redirect_to(outlet_page(outlet, anchor: "acheter"), alert: t("my_semisto.semos_outlets.confirm_required"))
      end

      voucher = Semos::Purchase.buy!(member: current_member, outlet: outlet, quantity: params[:quantity])
      codes = voucher.promo_codes.order(:id).pluck(:code)
      notice = if codes.any?
        t("my_semisto.semos_outlets.bought_promo", count: codes.size, codes: codes.to_sentence, activity: outlet.training_type.name)
      else
        t("my_semisto.semos_outlets.bought", code: voucher.code, pole: outlet.pole.label)
      end
      redirect_to outlet_page(outlet, anchor: "bon-#{voucher.code}"), notice: notice
    rescue Semos::Ledger::Error => e
      redirect_to outlet_page(outlet, anchor: "acheter"), alert: e.message.upcase_first
    end

    private

    def load_context
      @wallet = SemosAccount.wallet_of(current_member)
    end

    # Ce que la marketplace montre : les débouchés des hubs du membre.
    def visible_outlets
      SemosOutlet.where(hub_id: MarketplaceListing.hubs_for(current_member).select(:id))
    end

    def outlet_page(outlet, anchor: nil)
      my_semisto_marketplace_outlet_path(outlet, anchor: anchor)
    end
  end
end
