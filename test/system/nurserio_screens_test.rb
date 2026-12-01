require "application_system_test_case"

# Nurserio (P.3) — captures PR de l'app interne pépinière avec données réalistes :
# la file de commandes, le détail (un bouton primaire + articles groupés), la vue
# Préparation imprimable, le jour de retrait (mobile) et les lots (desktop+mobile).
class NurserioScreensTest < ApplicationSystemTestCase
  include NurserioTestHelper

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "nurserio", hub: @hub)

    @site  = create_site(hub: @hub, name: "Pépinière des 4 Sources")
    @site2 = create_site(hub: @hub, name: "Pépinière du Coteau")
    @g9  = create_container(hub: @hub, name: "Godet 9", short_name: "G9")
    @c13 = create_container(hub: @hub, name: "Conteneur 1.3", short_name: "C1.3")
    @amel = create_species(latin: "Amelanchier canadensis")
    @cory = create_species(latin: "Corylus avellana")
    @batch_amel = create_batch(hub: @hub, site: @site, species: @amel, container: @g9, available: 80, price_euros: "8,50")
    @batch_cory = create_batch(hub: @hub, site: @site2, species: @cory, container: @c13, available: 40, price_euros: "12,00")
    create_batch(hub: @hub, site: @site, species: @cory, container: @g9, available: 0, status: "in_production", availability_label: "printemps 2027", price_euros: "6,50")

    @date = Date.current + 3

    # La commande vedette (détail) : membre, multi-sites, notes.
    @featured = create_order(hub: @hub, site: @site, status: "new", is_member: true,
                             customer_name: "Camille Verlaine", customer_email: "camille@example.com",
                             customer_phone: "+32 470 12 34 56", desired_pickup_on: @date,
                             notes: "Passera plutôt le matin.")
    add_line(@featured, @batch_amel, quantity: 5)
    add_line(@featured, @batch_cory, quantity: 3)

    other = create_order(hub: @hub, site: @site, status: "new", customer_name: "Jonas Petit", desired_pickup_on: @date + 1)
    add_line(other, @batch_amel, quantity: 2)

    # Deux commandes en préparation, même date, pour la picking list consolidée.
    a = create_order(hub: @hub, site: @site, status: "processing", customer_name: "Aline Roux", desired_pickup_on: @date)
    add_line(a, @batch_amel, quantity: 12)
    b = create_order(hub: @hub, site: @site, status: "processing", customer_name: "Marc Dubois", desired_pickup_on: @date)
    add_line(b, @batch_amel, quantity: 8)

    # Une commande prête pour le jour de retrait (aujourd'hui).
    ready = create_order(hub: @hub, site: @site, status: "ready", customer_name: "Sofia Lambert", desired_pickup_on: Date.current)
    add_line(ready, @batch_amel, quantity: 4)
  end

  def freeze_animations
    page.execute_script(<<~JS)
      const style = document.createElement("style");
      style.innerHTML = "*, *::before, *::after { animation: none !important; transition: none !important; }";
      document.head.appendChild(style);
    JS
  end

  test "la file de commandes" do
    sign_in_as @user
    visit nurserio_orders_path
    assert_selector "[data-testid=orders-table]"
    assert_selector "[data-testid=nurserio-tab-orders][aria-current=page]"
    assert_text "Camille Verlaine"
    freeze_animations
    screenshot_responsive "nurserio-commandes"
  end

  test "le détail d'une commande" do
    sign_in_as @user
    visit nurserio_order_path(@featured)
    assert_selector "[data-testid=order-stepper]"
    assert_selector "[data-testid=primary-action]"
    assert_selector "[data-testid=order-items]"
    assert_text "Camille Verlaine"
    freeze_animations
    screenshot_responsive "nurserio-detail-commande"
  end

  test "la vue Préparation imprimable" do
    sign_in_as @user
    visit nurserio_preparation_path(site_id: @site.id, on: @date.to_s)
    assert_selector "[data-testid=picking-list]"
    assert_selector "[data-testid=print-preparation]"
    # La feuille de style d'impression dédiée est bien présente.
    assert_selector "style[data-testid='preparation-print-styles']", visible: :all
    freeze_animations
    screenshot_responsive "nurserio-preparation"
  end

  test "le jour de retrait (mobile d'abord)" do
    sign_in_as @user
    page.driver.browser.manage.window.resize_to(*MOBILE)
    visit nurserio_pickups_path(site_id: @site.id)
    assert_selector "[data-testid=pickup-card]"
    assert_selector "[data-testid=pickup-tap]"
    assert_text "Sofia Lambert"
    freeze_animations
    screenshot_responsive "nurserio-retraits"
  end

  test "les lots (desktop et mobile)" do
    sign_in_as @user
    visit nurserio_lots_path
    assert_selector "[data-testid=lots-table]"
    assert_text "Amelanchier canadensis"
    freeze_animations
    screenshot_responsive "nurserio-lots"
  end
end
