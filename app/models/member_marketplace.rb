# v2 : la marketplace des membres, l'écran d'accueil (GET /api/v1/my/marketplace).
#
# Aucune règle d'accès n'est réécrite ici : c'est `MySemisto::MarketplaceController#index`
# de la v1, filtre pour filtre.
#   · les hubs lus : `MarketplaceListing.hubs_for` (ceux où le membre adhère),
#     tous réunis, comme la page v1 ;
#   · les annonces : celles EN LIGNE (`published`) de ces hubs. Une annonce
#     pas encore relue par la modération y est, avec sa mention « Pas encore
#     validée » (le modèle : « visible dès sa publication ») ; une annonce
#     archivée par son auteur ou retirée par la modération n'y est pas ;
#   · `pay` (« semos » ou « donation », `payable_with`) et `validated` (« 1 »,
#     « validées seulement ») restreignent les annonces, comme la v1 ; le don
#     cache aussi « Proposé par Semisto » (les débouchés ne se paient qu'en Semos) ;
#   · « Proposé par Semisto » : les débouchés en vente de ces hubs
#     (`SemosOutlet.on_sale`), cherchés sur le titre et le pôle, montrés quand
#     la v1 les montre (sans filtre de type, ou filtré sur eux) ;
#   · le lien « Modération » : là où la v1 le montre, pour qui modère au moins
#     un de ces hubs (`MarketplaceModerator.hub_ids_for`), avec le nombre
#     d'annonces des autres à relire ;
#   · filtré sur « Proposé par Semisto », le solde et les bons du membre (`semos`).
# Les libellés de prix, de quantité et de lieu sortent des aides de la v1
# (`MarketplaceHelper`) : la carte v2 dit exactement ce que dit la carte v1.
class MemberMarketplace
  QUERY_MAX = 100
  LIMIT = 200 # au-delà, `truncated` le dit ; la recherche resserre

  attr_reader :member, :kind, :q, :pay

  def initialize(member, kind: nil, filter: nil, q: nil, pay: nil, validated: nil)
    @member = member
    @kind = kind.to_s.presence_in(MarketplaceListing::KINDS)
    @semisto = filter.to_s == "semisto"
    # « Mes annonces » : les siennes, dans tous leurs états (la v1 `filter=mine`).
    @mine = filter.to_s == "mine"
    @kind = nil if @semisto # la v1 n'offre qu'un filtre à la fois
    @q = q.to_s.strip.first(QUERY_MAX)
    @pay = pay.to_s.presence_in(MarketplaceOrder::PAYMENT_KINDS)
    @validated = %w[1 true].include?(validated.to_s)
  end

  def semisto? = @semisto
  def validated? = @validated
  def mine? = @mine

  def hubs
    @hubs ||= MarketplaceListing.hubs_for(member).to_a
  end

  def as_json(*)
    {
      filters: { kind: kind, semisto: semisto?, mine: mine?, q: q.presence, pay: pay, validated: validated? },
      hubs: hubs.map { |h| { id: h.id, name: h.name } },
      moderation: moderation,
      outlets: outlets,
      semos: (semos if semisto?),
      announcements: announcements.first(LIMIT),
      truncated: announcements.size > LIMIT
    }
  end

  private

  def hub_ids = hubs.map(&:id)

  def helpers = ApplicationController.helpers

  def announcements
    @announcements ||= if semisto?
      []
    else
      scope = MarketplaceListing.where(hub_id: hub_ids).of_kind(kind).matching(q).payable_with(pay)
      scope = mine? ? scope.where(member: member) : scope.published
      scope = scope.where.not(validated_at: nil) if validated?
      scope.includes(:member, photos_attachments: :blob).newest_first.limit(LIMIT + 1)
                        .map { |listing| announcement(listing) }
    end
  end

  def announcement(listing)
    photo = listing.photos.first
    {
      id: listing.id, hub_id: listing.hub_id, kind: listing.kind,
      kind_label: I18n.t("marketplace.kinds_short.#{listing.kind}"),
      title: listing.title,
      author: { id: listing.member_id, name: listing.member.display_name },
      mine: listing.authored_by?(member),
      validated: listing.validated?,
      status: listing.status,
      price: [ helpers.marketplace_semos_label(listing), helpers.marketplace_donation_label(listing) ].compact
                                                                                                    .join(" #{I18n.t("marketplace.price.or")} "),
      location: helpers.marketplace_location_label(listing),
      online: listing.online?,
      stock: helpers.marketplace_stock_label(listing),
      photo_url: (photo_path(photo) if photo)
    }
  end

  # Comme la carte v1, une vignette 640 × 480 ; un fichier qu'on ne sait pas
  # redimensionner (HEIC sans libvips adéquat) part tel quel.
  def photo_path(photo)
    routes = Rails.application.routes.url_helpers
    return routes.rails_blob_path(photo, only_path: true) unless photo.variable?
    routes.rails_representation_path(photo.variant(resize_to_fill: [ 640, 480 ]), only_path: true)
  end

  # Comme la v1 : pas de débouchés sur un filtre de type (seul « Proposé par
  # Semisto » les montre alors), ni sur « Mes annonces », ni sur le don (un
  # débouché ne se paie qu'en Semos).
  def outlets
    return [] if kind || mine? || pay == "donation"
    outlets = SemosOutlet.where(hub_id: hub_ids).on_sale.includes(:pole).ordered.to_a
    words = q.split.map { |w| I18n.transliterate(w).downcase }
    outlets = outlets.select { |o| words.all? { |w| I18n.transliterate("#{o.title} #{o.pole.label}").downcase.include?(w) } } if words.any?
    outlets.map { |outlet| outlet(outlet) }
  end

  def outlet(outlet)
    remaining = outlet.remaining_for(member)
    {
      id: outlet.id, hub_id: outlet.hub_id, title: outlet.title,
      description: outlet.description.presence,
      pole: outlet.pole.label,
      price: I18n.t("marketplace.price.semos", amount: Semos.amount(outlet.price_cents)),
      details: detail_outlet(outlet, remaining)
    }
  end

  # Les mentions du bas de la carte v1 (`_outlet_card`).
  def detail_outlet(outlet, remaining)
    if remaining&.zero?
      return [ outlet.sold_out? ? I18n.t("my_semisto.semos_outlets.sold_out") : I18n.t("my_semisto.semos_outlets.cap_reached") ]
    end
    details = []
    details << I18n.t("my_semisto.semos_outlets.stock", count: outlet.stock) unless outlet.stock.nil?
    if outlet.member_yearly_cap
      details << I18n.t("marketplace.semisto.left", count: [ outlet.member_yearly_cap - outlet.units_taken_by(member), 0 ].max)
    end
    details
  end

  # Filtré sur « Proposé par Semisto », la v1 montre aussi le solde et les bons
  # du membre (`MySemisto::MarketplaceController#load_semisto_wallet`).
  def semos
    wallet = SemosAccount.wallet_of(member)
    vouchers = member.semos_redemptions.includes(:promo_codes, outlet: %i[pole training_type]).recent_first.limit(SemosOutletScreen::VOUCHERS_LIMIT)
    {
      wallet: wallet && { status: wallet.status, balance_cents: wallet.balance_cents, spendable_cents: [ wallet.balance_cents - wallet.floor_cents.to_i, 0 ].max },
      vouchers: vouchers.map { SemosOutletScreen.voucher_json(_1) }
    }
  end

  def moderation
    moderated = MarketplaceModerator.hub_ids_for(member) & hub_ids
    return nil if moderated.empty?
    { to_reread: MarketplaceListing.awaiting_review.where(hub_id: moderated).where.not(member: member).count }
  end
end
