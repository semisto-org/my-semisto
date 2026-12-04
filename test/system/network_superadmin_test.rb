require "application_system_test_case"

# ISC-237/238 : l'écran superadmin du réseau, en React (`/app/network/hubs`).
# /network y atterrit DIRECTEMENT (pas de squelette « Bientôt disponible ») ;
# la table et le formulaire de provisioning ne débordent pas au téléphone ; et
# un hub se crée de bout en bout, jusqu'à sa fiche qui l'annonce.
class NetworkSuperadminSystemTest < ApplicationSystemTestCase
  setup { @user = users(:one).tap { |u| u.update!(superadmin: true) } }

  # Un champ contrôlé par React : sa valeur passe par le setter natif, puis
  # l'événement que React écoute.
  def saisir(libelle, valeur)
    page.execute_script(<<~JS, find_field(libelle), valeur)
      const [el, v] = arguments
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value").set.call(el, v)
      el.dispatchEvent(new Event("input", { bubbles: true }))
    JS
  end

  def debord
    page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
  end

  test "network root lands on the hubs table; a hub is provisioned up to its page" do
    sign_in_as @user

    visit network_root_path
    assert_current_path "/app/network/hubs"
    assert_selector "[data-testid=network-hubs] [data-testid=hub-row]", minimum: 1
    assert_selector "[data-testid=github-state]"
    assert_no_text "Bientôt disponible"
    en_mobile do |viewport|
      assert_equal 390, viewport, "le viewport doit vraiment faire 390 px, sinon la mesure ment"
      assert_operator debord, :<=, 0, "la table des hubs fait déborder la page à 390 px"
    end
    screenshot_fullpage("network-dashboard")

    js_click "[data-testid=new-hub]"
    assert_current_path "/app/network/hubs/new"
    assert_selector "[data-testid=new-hub-form] form"
    en_mobile { assert_operator debord, :<=, 0, "le formulaire de provisioning fait déborder la page à 390 px" }
    screenshot_fullpage("network-hub-provisioning-form")

    saisir "Nom (obligatoire)", "Semisto Occitanie"
    saisir "Pays", "FR"
    saisir "E-mail de l'admin initial (obligatoire)", "oc-admin@exemple.org"
    saisir "Nom de l'admin", "Léa Fictive"
    js_click "[data-testid=submit-hub]"

    assert_selector "[data-testid=hub-annonce]", text: "Hub « Semisto Occitanie » créé. L'admin initial a reçu son invitation."
    hub = Hub.find_by!(name: "Semisto Occitanie")
    assert_current_path "/app/network/hubs/#{hub.id}"
    assert_selector "[data-testid=hub-name]", text: "Semisto Occitanie"
    assert_selector "[data-testid=stat-active-members]"
    assert_equal "hq", hub.hq_project.kind
    screenshot_fullpage("network-hub-page")
  end
end
