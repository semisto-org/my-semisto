module MySemisto
  # 2026-10-28 — LA MARKETPLACE DES MEMBRES (Michael), étape 1 : les annonces.
  #   index     → « Proposé par Semisto » (les débouchés des pôles en vente,
  #               et, filtré sur eux, le solde et les bons du membre),
  #               puis les annonces des membres du hub, filtrables par type
  #               et « Mes annonces », par mode de paiement et « validées
  #               seulement », et cherchables (étape 4) ;
  #   show      → une annonce, avec la mention « pas encore validée » ;
  #   new/create, edit/update → publier, corriger (l'auteur seul) ;
  #   archive / republish → la retirer de la marketplace, l'y remettre.
  #   review    → étape 2 : la file « À relire » des modérateurs ;
  #   approve / withdraw → valider (badge, récompense) ou retirer avec un motif.
  #
  # Publier est un geste personnel : en prise d'identité, un admin voit les
  # pages mais n'écrit rien à la place du membre.
  class MarketplaceController < BaseController
    before_action :require_asbl_member!
    before_action :refuse_impersonation, only: %i[create update archive republish approve withdraw]
    before_action :set_hubs
    before_action :set_moderated_hub_ids
    before_action :set_own_listing, only: %i[edit update archive republish]
    before_action :set_moderated_listing, only: %i[approve withdraw]

    def index
      # Les filtres « moyen de paiement » et « validées » n'existent pas dans l'écran React.
      return if params[:pay].blank? && params[:validated].blank? && redirige_vers_react

      @kind = params[:kind].presence_in(MarketplaceListing::KINDS)
      @mine = params[:filter] == "mine"
      @semisto = params[:filter] == "semisto"
      @q = params[:q].to_s.strip.first(100)
      @pay = params[:pay].presence_in(MarketplaceOrder::PAYMENT_KINDS)
      @validated = params[:validated] == "1"
      scope = MarketplaceListing.where(hub_id: @hubs.select(:id)).of_kind(@kind).matching(@q).payable_with(@pay)
      scope = @mine ? scope.where(member: current_member) : scope.published
      scope = scope.where.not(validated_at: nil) if @validated
      scope = scope.none if @semisto
      @listings = scope.includes(:member, photos_attachments: :blob).newest_first
      @outlets = @mine || (@kind && !@semisto) || @pay == "donation" ? [] : matching_outlets
      load_semisto_wallet if @semisto
      @to_review = review_scope.count if @moderated_hub_ids.any?
    end

    def show
      @listing = MarketplaceListing.where(hub_id: @hubs.select(:id)).find_by(id: params[:id])
      return head(:not_found) unless @listing
      @moderator = moderates?(@listing)
      @open_order = @listing.orders.open.find_by(buyer: current_member)
      return head(:not_found) if @listing.archived? && !@listing.authored_by?(current_member)
      return head(:not_found) if @listing.withdrawn? && !@listing.authored_by?(current_member) && !@moderator

      redirige_vers_react(id: @listing.id)
    end

    def review
      return head(:not_found) if @moderated_hub_ids.empty?
      return if redirige_vers_react

      @listings = review_scope.includes(:member, photos_attachments: :blob).order(:published_at, :id)
    end

    def approve
      return redirect_back_to_review(alert: t("marketplace.moderation.own_listing")) if @listing.authored_by?(current_member)
      return redirect_back_to_review(alert: t("marketplace.moderation.not_published")) unless @listing.published?
      reward = @listing.validate_by!(current_member)
      notice = reward ? t("marketplace.moderation.approved_rewarded", name: @listing.member.display_name) : t("marketplace.moderation.approved")
      redirect_back_to_review(notice: notice)
    end

    def withdraw
      reason = params[:withdrawal_reason].to_s.strip
      return redirect_back_to_review(alert: t("marketplace.moderation.own_listing")) if @listing.authored_by?(current_member)
      return redirect_back_to_review(alert: t("marketplace.moderation.not_published")) unless @listing.published?
      return redirect_back_to_review(alert: t("marketplace.moderation.reason_required")) if reason.blank?
      @listing.withdraw_by!(current_member, reason)
      redirect_back_to_review(notice: t("marketplace.moderation.withdrawn", name: @listing.member.display_name))
    end

    def new
      return if redirige_vers_react_sauf_ancienne

      @listing = MarketplaceListing.new(hub: default_hub, kind: params[:kind].presence_in(MarketplaceListing::KINDS) || "product")
    end

    def create
      @listing = MarketplaceListing.new(listing_params.merge(member: current_member, hub: chosen_hub, status: "published"))
      attach_photos(@listing)
      if @listing.save
        redirect_to my_semisto_path("/marketplace/#{@listing.id}"), notice: t("marketplace.flash.published")
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit
      redirige_vers_react_sauf_ancienne(id: @listing.id)
    end

    def update
      @listing.assign_attributes(listing_params)
      remove_photos(@listing)
      attach_photos(@listing)
      if @listing.save
        redirect_to my_semisto_path("/marketplace/#{@listing.id}"), notice: t("marketplace.flash.updated")
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def archive
      @listing.update!(status: "archived")
      redirect_to my_semisto_path("/marketplace?filter=mine"), notice: t("marketplace.flash.archived")
    end

    def republish
      @listing.update!(status: "published")
      redirect_to my_semisto_path("/marketplace/#{@listing.id}"), notice: t("marketplace.flash.republished")
    end

    private

    # 2026-11-03 (Michael) — « Proposé par Semisto » est devenu l'endroit où
    # l'on dépense ses Semos auprès des pôles : le solde, et les bons du membre.
    def load_semisto_wallet
      @redemptions = current_member.semos_redemptions.includes(:promo_codes, outlet: %i[pole training_type]).recent_first.limit(30)
      @wallet = SemosAccount.wallet_of(current_member)
      return unless @wallet
      @balance_cents = @wallet.balance_cents
      @spendable_cents = [ @balance_cents - @wallet.floor_cents.to_i, 0 ].max
    end

    # « Proposé par Semisto » suit la recherche : chaque mot dans le titre ou
    # le pôle du débouché (accents et casse ignorés).
    def matching_outlets
      outlets = SemosOutlet.where(hub_id: @hubs.select(:id)).on_sale.includes(:pole).ordered.to_a
      words = @q.split.map { |w| I18n.transliterate(w).downcase }
      return outlets if words.empty?
      outlets.select do |outlet|
        text = I18n.transliterate("#{outlet.title} #{outlet.pole.label}").downcase
        words.all? { |w| text.include?(w) }
      end
    end

    def set_hubs
      @hubs = MarketplaceListing.hubs_for(current_member)
    end

    def set_moderated_hub_ids
      @moderated_hub_ids = MarketplaceModerator.hub_ids_for(current_member) & @hubs.pluck(:id)
    end

    def moderates?(listing) = @moderated_hub_ids.include?(listing.hub_id)

    # La file : les annonces en ligne, pas encore relues, des autres membres.
    def review_scope
      MarketplaceListing.awaiting_review.where(hub_id: @moderated_hub_ids).where.not(member: current_member)
    end

    def set_moderated_listing
      @listing = MarketplaceListing.where(hub_id: @moderated_hub_ids).find_by(id: params[:id])
      head(:not_found) unless @listing
    end

    # Retour à la file quand on en vient, à l'annonce sinon.
    def redirect_back_to_review(**flash)
      target = params[:from] == "review" ? "/marketplace/review" : "/marketplace/#{@listing.id}"
      redirect_to my_semisto_path(target), **flash
    end

    def set_own_listing
      @listing = MarketplaceListing.where(member: current_member).find_by(id: params[:id])
      head(:not_found) unless @listing
    end

    def chosen_hub
      @hubs.find_by(id: params.dig(:marketplace_listing, :hub_id)) || default_hub
    end

    # Le hub de son portefeuille Semos d'abord : c'est là qu'il paiera et sera payé.
    def default_hub
      wallet_hub = Semos::Wallet.hub_for(current_member)
      (wallet_hub if @hubs.include?(wallet_hub)) || @hubs.first
    end

    def listing_params
      params.fetch(:marketplace_listing, {}).permit(*MarketplaceListing::EDITABLE_ATTRIBUTES)
    end

    def attach_photos(listing)
      files = Array(params.dig(:marketplace_listing, :photos)).compact_blank
      listing.photos.attach(files) if files.any?
    end

    def remove_photos(listing)
      ids = Array(params[:remove_photo_ids]).compact_blank.map(&:to_i)
      listing.photos.where(id: ids).each(&:purge_later) if ids.any?
    end

    def refuse_impersonation
      redirect_to my_semisto_path("/marketplace"), alert: t("marketplace.impersonation_refused") if impersonating?
    end
  end
end
