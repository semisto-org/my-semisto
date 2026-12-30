# v2 : un débouché des pôles dans la marketplace (« Proposé par Semisto »),
# comme l'écran My Semisto `MySemisto::SemosOutletsController#show` et sa vue
# `my_semisto/semos_outlets/show` : ce que le débouché donne, ce qui reste au
# membre (plafond, stock, date), l'état de l'achat et les bons du membre pour ce
# débouché.
#
# Aucune règle n'est réécrite ici :
#   · on voit les débouchés des hubs d'adhésion du membre, comme la
#     marketplace (`MarketplaceListing.hubs_for`) ; un débouché qui n'est plus
#     en vente reste lisible pour qui y a des bons, sinon introuvable ;
#   · l'état de l'achat suit la vue v1 dans son ordre (pas de portefeuille,
#     autre hub, plus en vente, épuisé ou plafond atteint, gelé, ouvert) ;
#   · acheter reste `Semos::Purchase.buy!`.
# Les montants sortent en centi-Semos ; les phrases, telles que la v1 les dit.
class SemosOutletScreen
  VOUCHERS_LIMIT = 30

  attr_reader :member

  def initialize(member, outlet_id)
    @member = member
    @outlet_id = outlet_id
  end

  def outlet
    return @outlet if defined?(@outlet)
    @outlet = SemosOutlet.where(hub_id: MarketplaceListing.hubs_for(member).select(:id))
                         .includes(:pole, :training_type).find_by(id: @outlet_id)
  end

  def vouchers
    @vouchers ||= member.semos_redemptions.where(outlet: outlet).includes(:promo_codes, outlet: %i[pole training_type]).recent_first.limit(VOUCHERS_LIMIT).to_a
  end

  # Introuvable, comme la v1 (404) : hors des hubs du membre, ou plus en vente
  # sans bon à y relire.
  def found? = outlet.present? && (outlet.on_sale? || vouchers.any?)

  def wallet
    return @wallet if defined?(@wallet)
    @wallet = SemosAccount.wallet_of(member)
  end

  def remaining = defined?(@remaining) ? @remaining : (@remaining = outlet.remaining_for(member))

  # L'état du cadre d'achat, dans l'ordre de la vue v1.
  def state
    if wallet.nil? then "no_wallet"
    elsif wallet.hub_id != outlet.hub_id then "other_hub"
    elsif !outlet.on_sale? then "not_on_sale"
    elsif remaining&.zero? then outlet.sold_out? ? "sold_out" : "cap_reached"
    elsif wallet.active? then "open"
    else "frozen"
    end
  end

  def as_json(*)
    pole = outlet.pole
    current = state
    {
      id: outlet.id,
      hub_id: outlet.hub_id,
      title: outlet.title,
      description: outlet.description.presence,
      pole: pole.label,
      price_cents: outlet.price_cents,
      promo_offer: (I18n.t("my_semisto.semos_outlets.promo_offer", amount: self.class.euros(outlet.promo_amount_cents), activity: outlet.training_type.name) if outlet.promo_voucher?),
      details: details,
      wallet: (wallet_json if %w[no_wallet other_hub].exclude?(current)),
      purchase: {
        state: current,
        message: state_message(current),
        max_quantity: ([ remaining || Semos::Purchase::MAX_QUANTITY, Semos::Purchase::MAX_QUANTITY ].min if current == "open"),
        confirm: (I18n.t("my_semisto.semos_outlets.confirm", price: Semos.amount(outlet.price_cents), pole: pole.label) if current == "open")
      },
      vouchers: vouchers.map { self.class.voucher_json(_1) }
    }
  end

  # Un bon, comme `my_semisto/semos_outlets/_redemptions` le montre.
  def self.voucher_json(voucher)
    {
      code: voucher.code,
      title: voucher.title,
      quantity: voucher.quantity,
      pole: voucher.outlet.pole.label,
      outlet_id: voucher.outlet_id,
      created_on: voucher.created_at.to_date,
      date_text: I18n.l(voucher.created_at.to_date, format: "%-d %B %Y"),
      amount_cents: voucher.amount_cents,
      status: voucher.status,
      status_label: I18n.t("my_semisto.semos_outlets.statuses.#{voucher.status}"),
      promo_codes: voucher.promo_codes.sort_by(&:id).map do |promo|
        { code: promo.code, used: promo.uses_count.positive?,
          label: I18n.t("my_semisto.semos_outlets.promo_code", activity: voucher.outlet.training_type&.name, amount: euros(promo.amount_cents)) }
      end
    }
  end

  def self.euros(cents) = ActiveSupport::NumberHelper.number_to_currency(cents / 100.0, unit: "€", separator: ",", delimiter: " ", format: "%n %u")

  private

  def wallet_json
    { status: wallet.status, balance_cents: wallet.balance_cents, spendable_cents: [ wallet.balance_cents - wallet.floor_cents.to_i, 0 ].max }
  end

  def details
    list = []
    if outlet.member_yearly_cap
      left = [ outlet.member_yearly_cap - outlet.units_taken_by(member), 0 ].max
      list << { kind: "cap", text: I18n.t(outlet.pole_wide_cap? ? "my_semisto.semos_outlets.cap_shared" : "my_semisto.semos_outlets.cap",
                                          cap: outlet.member_yearly_cap, pole: outlet.pole.label, left: left) }
    end
    list << { kind: "stock", text: I18n.t("my_semisto.semos_outlets.stock", count: outlet.stock) } unless outlet.stock.nil?
    list << { kind: "until", text: I18n.t("my_semisto.semos_outlets.until", date: Semos.date(outlet.available_until, year: false)) } if outlet.available_until
    list
  end

  def state_message(current)
    case current
    when "no_wallet" then I18n.t("marketplace.semisto.no_wallet")
    when "other_hub" then I18n.t("semos.purchase.errors.other_hub").upcase_first
    when "not_on_sale" then I18n.t("marketplace.semisto.not_on_sale")
    when "sold_out" then I18n.t("my_semisto.semos_outlets.sold_out")
    when "cap_reached" then I18n.t("my_semisto.semos_outlets.cap_reached")
    when "frozen" then I18n.t("my_semisto.semos_outlets.frozen")
    end
  end
end
