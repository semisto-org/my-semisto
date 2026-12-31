require "test_helper"

# v2, la page d'une annonce et le formulaire pour publier ou corriger la sienne
# (`/api/v1/my/marketplace/listings`), jumeaux de `MySemisto::MarketplaceController`
# (show, new/create, edit/update, archive, republish). Ce que ce banc gèle :
# - lire : mes hubs d'adhésion seulement ; archivée, l'auteur seul ; retirée,
#   l'auteur ou un modérateur de son hub (avec le motif) ; sinon 404 ;
# - publier dans un de mes hubs (le hub du portefeuille d'abord), retirer,
#   remettre en ligne : l'auteur seul, sinon 404 ;
# - corriger : l'auteur, ou un admin du hub (le badge et l'auteur restent) ;
# - les règles du modèle : prix, lieu, case « jardin-forêt », retour en relecture ;
# - les photos : un envoi direct à moi, de ce hub, et une vraie image ;
# - un geste de l'écran : refusé à un jeton Bearer, en prise d'identité, et
#   depuis une autre origine ;
# - « Mes annonces » dans la grille, tous états confondus.
# Personnes fictives.
class ApiMyMarketplaceListingsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze
  PNG = File.binread(Rails.root.join("test/fixtures/files/avatar.png")).freeze

  setup do
    @wallonie = hubs(:wallonie)
    @catalunya = hubs(:catalunya)
    @me = users(:two) # membre de Semisto Wallonie seulement, sans rôle d'admin
    @admin = users(:one) # admin des deux hubs, donc modérateur des deux
    @me.member.update!(name: "Léa Exemple")
    @admin.member.update!(name: "Camille Fictive")
    @mine = listing!(member: @me.member, title: "Confiture de cornouilles", price_semos: "0,5", unit: "le pot")
    @other = listing!(title: "Figuier greffé")
  end

  def listing!(member: @admin.member, hub: @wallonie, **attrs)
    MarketplaceListing.create!({ hub: hub, member: member, kind: "product", price_semos: "1", donation_euros: "20",
                                 stock: 5, location_kind: "pickup", location: "Yvoir", forest_garden_pledge: true }.merge(attrs))
  end

  def body = JSON.parse(response.body)
  def read(id) = get("/api/v1/my/marketplace/listings/#{id}")
  def write(verb, path, headers: ORIGIN, **params) = send(verb, "/api/v1/my/marketplace/#{path}", params:, headers:, as: :json)

  def upload(name = "photo.png", bytes = PNG, type: "image/png", user: @me, hub: @wallonie)
    blob = ApiDirectUpload.reserve!(user: user, hub: hub, filename: name, byte_size: bytes.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(bytes), content_type: type)
    blob.upload(StringIO.new(bytes))
    blob.signed_id
  end

  def new_listing(**attrs)
    { kind: "product", title: "Greffons de pommier", price_semos: "2", donation_euros: "", unit: "le greffon",
      stock: "10", location_kind: "pickup", location: "Namur", forest_garden_pledge: true,
      description: "<div>Des <strong>greffons</strong> de variétés anciennes.</div>" }.merge(attrs)
  end

  test "the page of a listing: labels of the v1 card, the author, mine or not" do
    sign_in_as @me
    read @other.id
    assert_response :success
    page = body["marketplace_listing_page"]
    assert_equal [ "Figuier greffé", "Produit", "published", false, false, true ],
                 page.values_at("title", "kind_label", "status", "validated", "mine", "can_request")
    assert_equal %w[semos donation], page["price"].keys
    assert_equal "Retrait à Yvoir", page["location"]
    assert_equal "5 disponibles", page["stock"]
    assert_equal [ @admin.member.id, "Camille Fictive", "/my/directory/#{@admin.member.id}" ],
                 page["author"].values_at("id", "name", "directory_url")
    assert_nil page["hub"], "one hub only: the hub is not named"
    assert_not page["moderator"]

    read @mine.id
    assert body.dig("marketplace_listing_page", "mine")
    assert_not body.dig("marketplace_listing_page", "can_request"), "no request on my own listing"
  end

  test "archived: the author alone; withdrawn: the author or a moderator of its hub, with the reason" do
    archived = listing!(title: "Vieux sécateur")
    archived.update!(status: "archived")
    withdrawn = listing!(member: @me.member, title: "Cours de djembé")
    withdrawn.withdraw_by!(@admin.member, "Sans lien avec le jardin-forêt.")
    someone = listing!(title: "Taille-haie")
    someone.withdraw_by!(@admin.member, "Doublon.")

    sign_in_as @me
    read archived.id
    assert_response :not_found
    read someone.id
    assert_response :not_found
    read withdrawn.id
    assert_response :success
    assert_equal [ "withdrawn", "Sans lien avec le jardin-forêt." ],
                 body["marketplace_listing_page"].values_at("status", "withdrawal_reason")

    sign_in_as @admin
    read archived.id
    assert_response :success, "the author reads their archived listing"
    read withdrawn.id
    assert_response :success, "a moderator of the hub reads a withdrawn listing"
    assert_equal "Sans lien avec le jardin-forêt.", body.dig("marketplace_listing_page", "withdrawal_reason")
    read @mine.id
    assert body.dig("marketplace_listing_page", "moderator"), "a moderator gets the moderation link on a published listing"
  end

  test "the description never comes out with a script, an event handler or a javascript: link" do
    evil = '<div>Bon<script>alert(1)</script><img src="x" onerror="alert(2)"><a href="javascript:alert(3)">lien</a></div>'
    # Written by another client, straight into the stored body.
    @mine.description = evil
    @mine.save!(validate: false)
    sign_in_as @me
    read @mine.id
    shown = body.dig("marketplace_listing_page", "description_html")
    get "/api/v1/my/marketplace/listings/#{@mine.id}/edit"
    edited = body.dig("marketplace_listing_form", "listing", "description_html")
    [ shown, edited ].each do |html|
      assert_includes html, "Bon"
      assert_no_match(/<script/i, html)
      assert_no_match(/onerror/i, html)
      assert_no_match(/javascript:/i, html)
    end
  end

  test "a hub where I am not a member stays closed" do
    catalan = listing!(hub: @catalunya, title: "Oliviers en godet", location: "Girona")
    sign_in_as @me
    read catalan.id
    assert_response :not_found
    get "/api/v1/my/marketplace/listings/#{catalan.id}/edit"
    assert_response :not_found
  end

  test "the form: my hubs, the default hub, the kinds and the photo limits; edit fills my values" do
    sign_in_as @me
    get "/api/v1/my/marketplace/listings/new"
    assert_response :success
    form = body["marketplace_listing_form"]
    assert_equal [ @wallonie.id ], form["hubs"].map { _1["id"] }
    assert_equal @wallonie.id, form["default_hub_id"]
    assert_equal MarketplaceListing::KINDS, form["kinds"].map { _1["value"] }
    assert_equal [ 5, 10.megabytes ], form.values_at("max_photos", "max_photo_bytes")
    assert_nil form["listing"]

    get "/api/v1/my/marketplace/listings/#{@mine.id}/edit"
    assert_response :success
    values = body.dig("marketplace_listing_form", "listing")
    assert_equal [ "Confiture de cornouilles", "0,5", "20", "le pot", false, 5, "pickup", "Yvoir" ],
                 values.values_at("title", "price_semos", "donation_euros", "unit", "unlimited", "stock", "location_kind", "location")
  end

  test "someone else's listing is never edited, archived or republished: 404" do
    sign_in_as @me
    get "/api/v1/my/marketplace/listings/#{@other.id}/edit"
    assert_response :not_found
    write :patch, "listings/#{@other.id}", title: "Pris"
    assert_response :not_found
    write :patch, "listings/#{@other.id}/archive"
    assert_response :not_found
    assert_equal [ "Figuier greffé", "published" ], [ @other.reload.title, @other.status ]
  end

  test "an admin of the hub corrects a member's listing: the author and the badge stay, no pledge asked" do
    @mine.validate_by!(@admin.member)
    sign_in_as @admin
    post switch_hub_path(@wallonie) # the hub the photo is reserved in
    read @mine.id
    assert body.dig("marketplace_listing_page", "can_edit")
    get "/api/v1/my/marketplace/listings/#{@mine.id}/edit"
    assert_response :success
    assert_equal [ false, "Léa Exemple" ], body.dig("marketplace_listing_form", "listing").values_at("mine", "author_name")

    write :patch, "listings/#{@mine.id}", title: "Confiture de cornouilles sauvages", description: "<div>Corrigée.</div>",
                                          photos: [ upload(user: @admin) ]
    assert_response :success
    assert_equal I18n.t("marketplace.flash.updated_by_admin"), body.dig("marketplace_listing", "message")
    @mine.reload
    assert_equal [ "Confiture de cornouilles sauvages", @me.member, "published", true, 1 ],
                 [ @mine.title, @mine.member, @mine.status, @mine.validated?, @mine.photos.count ]
    assert_includes @mine.description.body.to_html, "Corrigée."

    write :patch, "listings/#{@mine.id}", title: ""
    assert_response :unprocessable_content, "the model's rules still hold"
    %w[archive republish].each do |gesture|
      write :patch, "listings/#{@mine.id}/#{gesture}"
      assert_response :not_found, "#{gesture} stays the author's"
    end
  end

  test "an admin corrects a withdrawn listing without putting it back online; an archived one stays closed" do
    @mine.withdraw_by!(@admin.member, "Titre à revoir.")
    sign_in_as @admin
    write :patch, "listings/#{@mine.id}", title: "Confiture"
    assert_response :success
    assert_equal [ "Confiture", "withdrawn" ], [ @mine.reload.title, @mine.status ]

    @mine.update!(status: "archived")
    write :patch, "listings/#{@mine.id}", title: "Autre"
    assert_response :not_found
  end

  test "a designated moderator, or an admin of another hub only, does not edit" do
    MarketplaceModerator.create!(hub: @wallonie, member: @me.member)
    Membership.find_by(user: @me, hub: @catalunya)&.destroy
    Membership.create!(user: @me, hub: @catalunya, role: "admin")
    sign_in_as @me
    read @other.id
    assert_equal [ true, false ], body["marketplace_listing_page"].values_at("moderator", "can_edit")
    get "/api/v1/my/marketplace/listings/#{@other.id}/edit"
    assert_response :not_found
    write :patch, "listings/#{@other.id}", title: "Pris"
    assert_response :not_found
  end

  test "publish: online at once, awaiting review, in my hub, with its description and photo" do
    sign_in_as @me
    assert_difference -> { MarketplaceListing.count }, 1 do
      write :post, "listings", **new_listing(photos: [ upload ])
    end
    assert_response :created
    assert_equal I18n.t("marketplace.flash.published"), body.dig("marketplace_listing", "message")
    listing = MarketplaceListing.find(body.dig("marketplace_listing", "id"))
    assert_equal [ @me.member, @wallonie, "published", false ], [ listing.member, listing.hub, listing.status, listing.validated? ]
    assert_equal [ "Greffons de pommier", 200, nil, 10 ], [ listing.title, listing.price_semos_cents, listing.donation_cents, listing.stock ]
    assert_includes listing.description.body.to_html, "<strong>greffons</strong>"
    assert_equal [ "image/png" ], listing.photos.map { _1.blob.content_type }
  end

  test "publish to a hub where I am not a member falls back to my default hub" do
    sign_in_as @me
    write :post, "listings", **new_listing(hub_id: @catalunya.id)
    assert_response :created
    assert_equal @wallonie, MarketplaceListing.find(body.dig("marketplace_listing", "id")).hub
  end

  test "the model's rules answer with named fields, nothing is written" do
    sign_in_as @me
    assert_no_difference -> { MarketplaceListing.count } do
      write :post, "listings", **new_listing(title: "", price_semos: "", donation_euros: "", location: "", forest_garden_pledge: false)
    end
    assert_response :unprocessable_content
    assert_equal "invalid", body.dig("error", "code")
    fields = body.dig("error", "fields")
    assert_includes fields.keys, "title"
    assert_includes fields.keys, "location"
    assert_includes fields.keys, "forest_garden_pledge"
    assert_includes fields.keys, "base", "no price at all"

    write :post, "listings", **new_listing(price_semos: "-1")
    assert_includes body.dig("error", "fields").keys, "price_semos", "named as the form field, not price_semos_cents"
  end

  test "a photo must be one: a text file announced as PNG is refused, nothing is written" do
    sign_in_as @me
    assert_no_difference -> { MarketplaceListing.count } do
      write :post, "listings", **new_listing(photos: [ upload("photo.png", "pas une image du tout", type: "image/png") ])
    end
    assert_response :unprocessable_content
    assert_equal "invalid", body.dig("error", "code")
    assert body.dig("error", "fields", "photos").present?
  end

  test "a photo sent by someone else, or for another hub, is refused" do
    sign_in_as @me
    write :post, "listings", **new_listing(photos: [ upload(user: @admin) ])
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", body.dig("error", "code")
    write :post, "listings", **new_listing(photos: [ upload(hub: @catalunya) ])
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", body.dig("error", "code")
  end

  test "edit: values change, a ticked photo leaves, a new one arrives; the title change sends it back to review" do
    @mine.photos.attach(io: StringIO.new(PNG), filename: "ancienne.png", content_type: "image/png")
    @mine.update_columns(validated_at: Time.current)
    old = @mine.photos.attachments.first
    sign_in_as @me
    write :patch, "listings/#{@mine.id}", title: "Confiture de cornouilles bio", price_semos: "1", forest_garden_pledge: true,
                                          remove_photo_ids: [ old.id ], photos: [ upload("nouvelle.png") ]
    assert_response :success
    assert_equal I18n.t("marketplace.flash.updated"), body.dig("marketplace_listing", "message")
    @mine.reload
    assert_equal [ "Confiture de cornouilles bio", 100, false ], [ @mine.title, @mine.price_semos_cents, @mine.validated? ]
    assert_equal [ "nouvelle.png" ], @mine.photos.map { _1.filename.to_s }
  end

  test "an invalid edit keeps the photos it would have removed" do
    @mine.photos.attach(io: StringIO.new(PNG), filename: "ancienne.png", content_type: "image/png")
    old = @mine.photos.attachments.first
    sign_in_as @me
    write :patch, "listings/#{@mine.id}", title: "", remove_photo_ids: [ old.id ]
    assert_response :unprocessable_content
    assert_equal [ "ancienne.png" ], @mine.reload.photos.map { _1.filename.to_s }
    assert_equal "Confiture de cornouilles", @mine.title
  end

  test "archive then republish my listing" do
    sign_in_as @me
    write :patch, "listings/#{@mine.id}/archive"
    assert_response :success
    assert_equal [ "archived", I18n.t("marketplace.flash.archived") ], body["marketplace_listing"].values_at("status", "message")
    assert @mine.reload.archived?
    write :patch, "listings/#{@mine.id}/republish"
    assert_response :success
    assert_equal [ "published", I18n.t("marketplace.flash.republished") ], body["marketplace_listing"].values_at("status", "message")
    assert @mine.reload.published?
  end

  # Comme la v1 (le modèle et `withdrawn_hint_author` : « Tu peux la corriger
  # puis la remettre en ligne ») : l'auteur remet en ligne une annonce retirée
  # par la modération, mais sans badge. Elle repasse dans la file « à relire »
  # de son hub, et un modérateur peut la retirer de nouveau : la modération
  # n'est pas contournée.
  test "a listing withdrawn by moderation comes back online unvalidated, in the review queue again" do
    @mine.validate_by!(@admin.member)
    @mine.withdraw_by!(@admin.member, "Sans lien avec le jardin-forêt.")
    assert_not MarketplaceListing.awaiting_review.exists?(@mine.id)

    sign_in_as @me
    write :patch, "listings/#{@mine.id}/republish"
    assert_response :success
    @mine.reload
    assert @mine.published?
    assert_nil @mine.validated_at, "no badge: the withdrawal cleared it"
    assert MarketplaceListing.awaiting_review.where(hub: @wallonie).where.not(member: @admin.member).exists?(@mine.id),
           "back in the moderators' queue"

    @mine.withdraw_by!(@admin.member, "Toujours sans lien.")
    assert @mine.reload.withdrawn?
  end

  test "writes come from the screen only: a Bearer token reads but gets 403 screen_only" do
    token = ApiToken.create!(user: @me, hub: @wallonie, name: "essai", scopes: [ "projecto" ])
    bearer = { "Authorization" => "Bearer #{token.raw_token}" }
    get "/api/v1/my/marketplace/listings/#{@mine.id}", headers: bearer
    assert_response :success
    assert_no_difference -> { MarketplaceListing.count } do
      write :post, "listings", headers: bearer, **new_listing
    end
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")
    write :patch, "listings/#{@mine.id}/archive", headers: bearer
    assert_response :forbidden
    assert @mine.reload.published?
  end

  test "a write from another origin is refused" do
    sign_in_as @me
    write :patch, "listings/#{@mine.id}/archive", headers: { "Origin" => "https://ailleurs.exemple.org" }
    assert_response :forbidden
    assert_equal "cross_origin", body.dig("error", "code")
    assert @mine.reload.published?
  end

  test "while impersonating, the page reads but nothing is written in the member's name" do
    @admin.update!(superadmin: true)
    sign_in_as @admin
    post switch_hub_path(@wallonie)
    post network_impersonations_path, params: { user_id: @me.id, hub_id: @wallonie.id }
    assert_equal @me, ImpersonationSession.order(:id).last.target_user

    read @mine.id
    assert_response :success
    write :patch, "listings/#{@mine.id}/archive"
    assert_response :forbidden
    assert_equal [ "impersonation_refused", I18n.t("marketplace.impersonation_refused") ], body["error"].values_at("code", "message")
    assert @mine.reload.published?
  end

  test "members of the association only" do
    # Un compte d'un hub, sans adhésion à l'ASBL.
    product = Hub.create!(name: "Hub d\'essai", slug: "hub-essai").tap(&:ensure_default_structure!)
    outsider = User.create!(email_address: "ali.produit@exemple.org", password: "password")
    outsider.member.update!(name: "Ali Produit", city: "")
    Membership.create!(user: outsider, hub: product, role: "member")
    outsider.member.member_enrollments.destroy_all
    sign_in_as outsider
    read @other.id
    assert_response :forbidden
    assert_equal "not_a_member", body.dig("error", "code")
    write :post, "listings", **new_listing
    assert_response :forbidden
  end

  test "« Mes annonces » in the grid: all my listings, whatever their state, and no Semisto offers" do
    @mine.update!(status: "archived")
    withdrawn = listing!(member: @me.member, title: "Cours de djembé")
    withdrawn.withdraw_by!(@admin.member, "Sans lien avec le jardin-forêt.")
    sign_in_as @me
    get "/api/v1/my/marketplace", params: { filter: "mine" }
    assert_response :success
    cards = body.dig("my_marketplace", "announcements")
    assert_equal [ "Confiture de cornouilles", "Cours de djembé" ].sort, cards.map { _1["title"] }.sort
    assert_equal %w[archived withdrawn], cards.sort_by { _1["title"] }.map { _1["status"] }
    assert_empty body.dig("my_marketplace", "debouches").to_a
  end
end
