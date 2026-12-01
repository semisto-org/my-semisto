module Api
  module V1
    # 2026-10-29 — la marketplace des membres, en LECTURE par jeton (étape 4) :
    # les annonces en ligne du hub du jeton, comme le membre les voit dans My
    # Semisto, avec la même recherche et les mêmes filtres. `mine=true` donne
    # les siennes, dans tous leurs états.
    #
    # Publier, demander, accepter et confirmer « Reçu » restent des gestes du
    # membre dans My Semisto (session Member) : un jeton ne déplace pas de
    # Semos et ne paie pas un don à la place de quelqu'un.
    class MarketplaceListingsController < BaseController
      include MarketplaceApi

      LIMIT = 100

      def index
        scope = listings.of_kind(params[:kind].presence_in(MarketplaceListing::KINDS))
                        .matching(params[:q].to_s.first(100))
                        .payable_with(params[:pay].presence_in(MarketplaceOrder::PAYMENT_KINDS))
        scope = ActiveModel::Type::Boolean.new.cast(params[:mine]) ? scope.where(member: @member) : scope.published
        scope = scope.where.not(validated_at: nil) if ActiveModel::Type::Boolean.new.cast(params[:validated])
        limit = params[:limit].present? ? params[:limit].to_i.clamp(1, LIMIT) : 50
        offset = [ params[:offset].to_i, 0 ].max
        total = scope.count
        page = scope.includes(:member, :rich_text_description).newest_first.offset(offset).limit(limit)
        render json: { marketplace_listings: page.map { listing_json(_1) }, total: total, limit: limit, offset: offset }
      end

      def show
        listing = listings.find_by(id: params[:id])
        return render_error("not_found", :not_found) unless listing && (listing.published? || listing.authored_by?(@member))
        render json: { marketplace_listing: listing_json(listing, detail: true) }
      end

      private

      def listings = MarketplaceListing.visible_to(@member).where(hub: current_hub)
    end
  end
end
