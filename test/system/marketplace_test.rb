require "application_system_test_case"

# 2026-10-28 — la marketplace des membres dans un vrai navigateur : la liste
# (avec « Proposé par Semisto »), une annonce « pas encore validée », et la
# publication par le formulaire (unité, stock et commune qui se cachent).
class MarketplaceSystemTest < ApplicationSystemTestCase
  include PortailEnBancSysteme
  setup do
    admin = users(:one)
    @hub = admin.memberships.order(:created_at, :id).first.hub
    @michael = enrolled!("Michael Brasseur", "michael.marketplace@example.com")
    pole = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery")
    academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 1)
    @hub.semos_outlets.create!(pole: pole, title: "Godet ou jeune plant", price_cents: 100, active: true)
    @hub.semos_outlets.create!(pole: academy, title: "Visite d'un jardin-forêt", price_cents: 200, active: true)

    listing!(@michael, title: "Confiture de cornouilles", price_semos: "0,5", unit: "le pot", stock: 10, location: "Yvoir",
             photo: true, validated: true)
    listing!(enrolled!("Mohammad Ali", "mohammad.marketplace@example.com"), title: "Figuier greffé", price_semos: "1",
             donation_euros: "20", unit: "le figuier", stock: 5, location: "Beauvechain")
    listing!(enrolled!("François Dupont", "francois.marketplace@example.com"), kind: "service",
             title: "Initiation à la multiplication végétale", price_semos: "3", stock: nil, unlimited: true, location: "Namur",
             validated: true)
    listing!(enrolled!("Antoine Leroy", "antoine.marketplace@example.com"), kind: "service", title: "Peer review de design",
             price_semos: "2", stock: nil, unlimited: true, location_kind: "online", location: nil)
    @julie = enrolled!("Julie Martin", "julie.marketplace@example.com")
    @rental = listing!(@julie, kind: "rental", title: "Taille-haie électrique", price_semos: "3", stock: 1, location: "Ciney")
  end

  def enrolled!(name, email)
    member = Member.create!(email: email, name: name, locale: "fr")
    member.member_enrollments.create!(hub: @hub)
    member
  end

  def listing!(member, photo: false, validated: false, **attrs)
    listing = MarketplaceListing.new({ hub: @hub, member: member, kind: "product", location_kind: "pickup",
                                       forest_garden_pledge: true }.merge(attrs))
    listing.description = "<p>Récolté et préparé au jardin-forêt, sans sucre ajouté au-delà du nécessaire.</p>"
    listing.photos.attach(io: File.open(file_fixture("avatar.png")), filename: "photo.png", content_type: "image/png") if photo
    listing.validated_at = Time.current if validated
    listing.save!
    listing
  end

  def freeze_animations
    page.execute_script(<<~JS)
      const style = document.createElement("style");
      style.innerHTML = "*, *::before, *::after { animation: none !important; transition: none !important; }";
      document.head.appendChild(style);
    JS
  end

  def sign_in_member(member) = visit(my_semisto_verify_path(token: MySemisto::Token.login_link(member)))

  test "la liste, une annonce pas encore validée, puis publier la sienne" do
    sign_in_member(@michael)
    visit my_semisto_marketplace_path
    assert_selector "[data-testid=marketplace-outlet]", count: 2
    assert_selector "[data-testid=marketplace-card]", count: 5
    assert_selector "[data-testid=marketplace-status-validated]", count: 2
    freeze_animations
    screenshot_fullpage "marketplace-1-liste"

    find("#annonce-#{@rental.id} a").click
    assert_selector "[data-testid=marketplace-pending-notice]", text: "Pas encore validée"
    assert_text "3 Semos par journée"
    freeze_animations
    screenshot_fullpage "marketplace-2-annonce-non-validee"

    visit my_semisto_marketplace_path
    find("[data-testid=marketplace-publish]").click
    assert_selector "[data-testid=marketplace-form]"
    find("label", text: "Location").click
    assert_no_selector "[data-testid=marketplace-unit]"
    find("label", text: "Produit").click
    assert_selector "[data-testid=marketplace-unit]"
    find("[data-testid=marketplace-title]").set("Greffons de pommiers anciens")
    find("[data-testid=marketplace-price-semos]").set("0,3")
    find("[data-testid=marketplace-donation]").set("5")
    find("[data-testid=marketplace-unit]").set("le greffon")
    find("[data-testid=marketplace-stock]").set("40")
    find("[data-testid=marketplace-location]").set("Yvoir")
    find("[data-testid=marketplace-pledge]").check
    freeze_animations
    screenshot_fullpage "marketplace-3-formulaire"

    find("[data-testid=marketplace-submit]").click
    assert_selector "[data-testid=marketplace-pending-notice]", wait: ATTENTE_SERVEUR
    assert_text "0,3 Semos le greffon"
    assert_text "ou 5 € de don à Semisto"
    listing = MarketplaceListing.find_by!(title: "Greffons de pommiers anciens")
    assert_equal [ 30, 500, 40 ], [ listing.price_semos_cents, listing.donation_cents, listing.stock ]
    freeze_animations
    screenshot_fullpage "marketplace-4-annonce-publiee"
  end
end
