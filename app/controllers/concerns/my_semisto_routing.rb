# ISC-210.1 — préfixe d'URL du portail, résolu depuis la requête. Sur le host
# dédié (MY_SEMISTO_HOST), le portail est à la racine (préfixe "") ; partout
# ailleurs il vit sous "/my". Exposé aux vues comme `my_semisto_path`.
module MySemistoRouting
  extend ActiveSupport::Concern

  # Routes du portail re-déclarées HOST-AWARE sous leur nom naturel : ces
  # surcharges GAGNENT sur les helpers nommés de Rails (qui, eux, renvoient
  # toujours le préfixe /my — or sur my.semisto.org, /my/… tombait dans le
  # catch-all et revenait à l'accueil : cartes plantes, panier, callout
  # commande et POST de formulaires étaient tous cassés — bug Michael
  # 2026-07-10). Règle unique : dans le portail, ces helpers ou
  # `my_semisto_path`, jamais les helpers nommés bruts (gardé par
  # test/integration/my_semisto_dedicated_host_test.rb).
  HOST_AWARE_PATHS = {
    my_semisto_dashboard_path:          ->(*) { "/" },
    my_semisto_login_path:              ->(*) { "/login" },
    my_semisto_logout_path:             ->(*) { "/logout" },
    my_semisto_directory_path:          ->(*) { "/directory" },
    my_semisto_directory_member_path:   ->(id, *) { "/directory/#{my_semisto_param(id)}" },
    my_semisto_directory_join_path:     ->(*) { "/directory/join" },
    my_semisto_directory_snooze_path:   ->(*) { "/directory/snooze" },
    my_semisto_academy_path:            ->(*) { "/academy" },
    my_semisto_activity_path:           ->(id, *) { "/academy/#{my_semisto_param(id)}" },
    my_semisto_profile_path:            ->(*) { "/profile" },
    my_semisto_profile_visibility_path: ->(*) { "/profile/visibility" },
    my_semisto_profile_avatar_path:     ->(*) { "/profile/avatar" },
    my_semisto_news_item_path:           ->(id, *) { "/news/#{my_semisto_param(id)}" },
    # Epic #355 — espace « Membre de l'association » (adhésion + AG), sorti du profil.
    my_semisto_membership_path:                  ->(*) { "/membership" },
    my_semisto_membership_full_member_request_path: ->(*) { "/membership/full-member-request" },
    my_semisto_assembly_path:                    ->(id, *) { "/assemblies/#{my_semisto_param(id)}" },
    my_semisto_nursery_path:            ->(*) { "/nursery" },
    my_semisto_nursery_plant_path:      ->(id, *) { "/nursery/plants/#{my_semisto_param(id)}" },
    my_semisto_nursery_cart_path:       ->(*) { "/nursery/cart" },
    my_semisto_nursery_cart_item_path:  ->(id, *) { "/nursery/cart/items/#{my_semisto_param(id)}" },
    my_semisto_nursery_cart_batch_path: ->(id, *) { "/nursery/cart/batches/#{my_semisto_param(id)}" },
    my_semisto_nursery_checkout_path:   ->(*) { "/nursery/cart/checkout" },
    my_semisto_nursery_orders_path:     ->(*) { "/nursery/orders" },
    my_semisto_nursery_order_path:      ->(id, *) { "/nursery/orders/#{my_semisto_param(id)}" },
    # Base de données botanique (ISC-320→326).
    my_semisto_database_path:           ->(*) { "/database" },
    my_semisto_database_columns_path:   ->(*) { "/database/columns" },
    my_semisto_database_species_path:   ->(id, *) { "/database/species/#{my_semisto_param(id)}" },
    my_semisto_database_variety_path:   ->(id, *) { "/database/varieties/#{my_semisto_param(id)}" },
    my_semisto_palettes_path:           ->(*) { "/database/palettes" },
    my_semisto_palette_path:            ->(id, *) { "/database/palettes/#{my_semisto_param(id)}" },
    my_semisto_palette_entries_path:    ->(id, *) { "/database/palettes/#{my_semisto_param(id)}/entries" },
    my_semisto_palette_entry_path:      ->(palette, entry, *) { "/database/palettes/#{my_semisto_param(palette)}/entries/#{my_semisto_param(entry)}" },
    my_semisto_palette_cart_path:       ->(id, *) { "/database/palettes/#{my_semisto_param(id)}/cart" },
    my_semisto_palette_shares_path:     ->(id, *) { "/database/palettes/#{my_semisto_param(id)}/shares" },
    my_semisto_palette_share_path:      ->(palette, share, *) { "/database/palettes/#{my_semisto_param(palette)}/shares/#{my_semisto_param(share)}" },
    my_semisto_plant_thumbs_path:       ->(*) { "/database/thumbs" },
    my_semisto_plant_comments_path:     ->(*) { "/database/comments" },
    my_semisto_plant_comment_path:      ->(id, *) { "/database/comments/#{my_semisto_param(id)}" }
  }.freeze

  included do
    helper_method :my_semisto_path, :on_dedicated_host?, *HOST_AWARE_PATHS.keys
  end

  HOST_AWARE_PATHS.each do |name, builder|
    define_method(name) do |*args|
      options = (args.last.is_a?(Hash) ? args.pop : {}).compact # nil omis, comme Rails
      sub = instance_exec(*args, &builder)
      sub = "#{sub}?#{options.to_query}" if options.present?
      my_semisto_path(sub)
    end
  end

  private

  # id brut ou record répondant à to_param — même contrat que les helpers Rails.
  def my_semisto_param(value)
    value.respond_to?(:to_param) ? value.to_param : value.to_s
  end

  # Étape 8 — plus dédié du tout une fois l'adresse unique en place (`Adresse`).
  def on_dedicated_host? = Address.dedicated_portal?(request.host)

  # Construit un chemin du portail. `subpath` peut être "", "/", "login" ou
  # "/academy/5" ; le préfixe dépend du host courant.
  def my_semisto_path(subpath = "")
    sub = subpath.to_s
    sub = "/#{sub}" unless sub.empty? || sub.start_with?("/")

    if on_dedicated_host?
      sub.empty? ? "/" : sub
    else
      "/my#{sub}".chomp("/").presence || "/my"
    end
  end
end
