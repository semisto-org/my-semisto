# v2 : la page d'une annonce de la marketplace des membres, et le formulaire
# pour en publier ou en corriger une (`/api/v1/my/marketplace/listings`).
#
# Aucune règle n'est réécrite ici : c'est `MySemisto::MarketplaceController`
# de la v1, garde pour garde.
#   · les hubs lus : `MarketplaceListing.hubs_for` (ceux où le membre adhère) ;
#   · une annonce archivée ne se lit que par son auteur ; une annonce retirée
#     par la modération, par son auteur ou un modérateur de son hub ; sinon 404 ;
#   · le motif du retrait se lit par les mêmes ;
#   · corriger : l'auteur, ou un admin du hub pour une annonce qu'il peut lire
#     (`editable`) ; archiver, remettre en ligne : l'auteur seul (`own`).
# Les libellés de prix, de quantité et de lieu sortent des aides de la v1
# (`MarketplaceHelper`), comme pour la carte de la grille.
class MarketplaceListingPage
  attr_reader :member

  def initialize(member)
    @member = member
  end

  def hubs = @hubs ||= MarketplaceListing.hubs_for(member).to_a
  def hub_ids = hubs.map(&:id)
  def moderated_hub_ids = @moderated_hub_ids ||= MarketplaceModerator.hub_ids_for(member) & hub_ids

  # L'annonce que ce membre peut lire, ou nil (404).
  def readable(id)
    listing = MarketplaceListing.where(hub_id: hub_ids).find_by(id: id)
    return nil unless listing
    return nil if listing.archived? && !listing.authored_by?(member)
    return nil if listing.withdrawn? && !listing.authored_by?(member) && !moderates?(listing)
    listing
  end

  # La sienne seulement, dans tous ses états.
  def own(id) = MarketplaceListing.where(member: member).find_by(id: id)

  # La sienne, ou celle d'un autre membre dans un hub que j'administre. Être
  # désigné modérateur ne suffit pas : lui valide ou retire, sans réécrire.
  def editable(id)
    own(id) || readable(id)&.then { |listing| listing if administers?(listing) }
  end

  def administers?(listing) = admin_hub_ids.include?(listing.hub_id)
  def admin_hub_ids = @admin_hub_ids ||= NotebookTeamMember.admin_hub_ids(member) & hub_ids

  def moderates?(listing) = moderated_hub_ids.include?(listing.hub_id)

  # L'annonce d'un hub que je modère, dans l'état où elle est (`set_moderated_listing`).
  def moderated(id) = MarketplaceListing.where(hub_id: moderated_hub_ids).find_by(id: id.to_s[/\A\d+\z/])

  # La file « À relire » : les annonces en ligne, pas encore relues, des autres
  # membres (`MarketplaceController#review_scope`), les plus anciennes d'abord.
  def review_scope
    MarketplaceListing.awaiting_review.where(hub_id: moderated_hub_ids).where.not(member: member)
  end

  def review_json
    listings = review_scope.includes(:member, photos_attachments: :blob).order(:published_at, :id)
    {
      title: I18n.t("marketplace.moderation.review_title"),
      hint: I18n.t("marketplace.moderation.review_hint"),
      empty: I18n.t("marketplace.moderation.review_empty"),
      listings: listings.map { review_item(_1) }
    }
  end

  # Le hub de son portefeuille Semos d'abord : c'est là qu'il paiera et sera payé.
  def default_hub
    wallet_hub = Semos::Wallet.hub_for(member)
    (wallet_hub if hub_ids.include?(wallet_hub&.id)) || hubs.first
  end

  def show_json(listing)
    mine = listing.authored_by?(member)
    {
      id: listing.id,
      hub: (hub_json(listing.hub) if hubs.size > 1),
      kind: listing.kind,
      kind_label: I18n.t("marketplace.kinds.#{listing.kind}"),
      status: listing.status,
      validated: listing.validated?,
      title: listing.title,
      price: {
        semos: helpers.marketplace_semos_label(listing),
        donation: helpers.marketplace_donation_label(listing)
      },
      location: helpers.marketplace_location_label(listing),
      online: listing.online?,
      stock: helpers.marketplace_stock_label(listing),
      description_html: description_html(listing).presence,
      photos: listing.photos.map { photo_json(_1, [ 1200, 1200 ], :limit) },
      author: author_json(listing.member),
      mine: mine,
      withdrawal_reason: (listing.withdrawal_reason if listing.withdrawn?),
      reward: (reward_text(listing.reward) if mine && listing.reward),
      moderator: !mine && moderates?(listing) && listing.published?,
      can_edit: mine || administers?(listing),
      can_request: !mine && listing.published?,
      request: (request_json(listing) if !mine && listing.published?)
    }
  end

  # « Je prends », comme le formulaire de la v1 (`_request_form`) : les dates
  # déjà tenues d'une location, ma demande encore ouverte s'il y en a une, ou
  # ce qu'il faut pour demander (quantité au plus le stock, modes de paiement).
  def request_json(listing)
    open = listing.orders.open.find_by(buyer: member)
    seller = helpers.marketplace_first_name(listing.member)
    {
      booked: (listing.rental? ? listing.orders.holding_dates.where(ends_on: Date.current..).order(:starts_on).map { _1.period_label.upcase_first } : []),
      open_order: (open && { id: open.id, text: I18n.t("marketplace.orders.request.already", status: I18n.t("marketplace.orders.statuses.#{open.status}").downcase) }),
      sold_out: !listing.rental? && listing.stock == 0,
      rental: listing.rental?,
      today: Date.current.iso8601,
      max_quantity: listing.stock.nil? ? MarketplaceOrder::MAX_QUANTITY : [ listing.stock, MarketplaceOrder::MAX_QUANTITY ].min,
      payment_kinds: [ ([ "semos", helpers.marketplace_semos_label(listing) ] if listing.price_semos_cents),
                       ([ "donation", helpers.marketplace_donation_label(listing) ] if listing.donation_cents) ].compact
                       .map { |value, label| { value: value, label: label } },
      seller_first_name: seller,
      message_label: I18n.t("marketplace.orders.request.message", name: seller),
      message_placeholder: I18n.t(listing.rental? ? "marketplace.orders.request.message_placeholder_rental" : "marketplace.orders.request.message_placeholder"),
      hint: I18n.t("marketplace.orders.request.hint", name: seller)
    }
  end

  # Ce qu'il faut au formulaire : les hubs où publier, les valeurs à corriger.
  def form_json(listing = nil)
    {
      hubs: hubs.map { hub_json(_1) },
      default_hub_id: default_hub&.id,
      kinds: MarketplaceListing::KINDS.map { { value: _1, label: I18n.t("marketplace.kinds.#{_1}") } },
      max_photos: MarketplaceListing::MAX_PHOTOS,
      max_photo_bytes: MarketplaceListing::MAX_PHOTO_BYTES,
      photo_types: MarketplaceListing::PHOTO_TYPES,
      listing: (listing_values(listing) if listing)
    }
  end

  def review_item(listing)
    photo = listing.photos.first
    {
      id: listing.id,
      kind: listing.kind,
      kind_label: I18n.t("marketplace.kinds.#{listing.kind}"),
      title: listing.title,
      author: author_json(listing.member),
      published_on: I18n.l(listing.published_at.to_date, format: "%-d %B %Y"),
      price: [ helpers.marketplace_semos_label(listing), helpers.marketplace_donation_label(listing) ].compact.join(" #{I18n.t("marketplace.price.or")} "),
      excerpt: listing.description.present? ? listing.description.to_plain_text.truncate(280) : nil,
      photo_url: (photo_json(photo, [ 160, 120 ], :fill)[:url] if photo),
      validated: listing.validated?
    }
  end

  def listing_values(listing)
    {
      id: listing.id, hub_id: listing.hub_id, kind: listing.kind, title: listing.title, status: listing.status,
      description_html: description_html(listing),
      price_semos: listing.price_semos.to_s, donation_euros: listing.donation_euros.to_s,
      unit: listing.unit.to_s, unlimited: listing.unlimited_stock?, stock: listing.stock,
      location_kind: listing.location_kind, location: listing.location.to_s,
      validated: listing.validated?,
      mine: listing.authored_by?(member), author_name: listing.member.display_name,
      photos: listing.photos.map { photo_json(_1, [ 192, 192 ], :fill) }
    }
  end

  private

  def helpers = ApplicationController.helpers
  def routes = Rails.application.routes.url_helpers

  def hub_json(hub) = { id: hub.id, name: hub.name }

  # Le corps de la description passé au même assainisseur qu'ActionText,
  # jamais brut : il peut porter `<script>`, un `onerror` ou un lien
  # `javascript:` écrit par un autre client de l'API.
  def description_html(listing)
    body = listing.description&.body
    body ? helpers.sanitize_action_text_content(body).to_s : ""
  end

  def author_json(author)
    {
      id: author.id,
      name: author.display_name,
      initials: helpers.my_semisto_initials(author),
      avatar_url: (routes.rails_blob_path(author.avatar_image, only_path: true) if author.avatar_image.attached?),
      directory_url: "/my/directory/#{author.id}"
    }
  end

  def photo_json(photo, size, mode)
    url = if photo.variable?
      transformation = mode == :fill ? { resize_to_fill: size } : { resize_to_limit: size }
      routes.rails_representation_path(photo.variant(transformation), only_path: true)
    else
      routes.rails_blob_path(photo, only_path: true)
    end
    { id: photo.id, url: url }
  end

  def reward_text(reward)
    I18n.t(reward.paid? ? "marketplace.reward.paid" : "marketplace.reward.pending", amount: Semos.amount(reward.amount_cents))
  end
end
