require "application_system_test_case"

# Rechercher dans un canal (#1446) : la loupe de l'en-tête, la recherche à la
# frappe, et le résultat qui rouvre le fil SUR le message — même s'il date
# d'avant les 100 dernières lignes.
class MessagerieRechercheSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    @ami = User.create!(email_address: "ami-recherche@terranova.test", password: "password-ami-1234", full_name: "Ami Dupont")
    Membership.create!(user: @ami, hub: @hub, role: "member")

    projet = Project.create!(hub: @hub, name: "Verger Dupont", kind: "circle", creator: @user)
    projet.project_memberships.find_or_create_by!(user: @user)
    outil = projet.tools.find_by(kind: "campfire") || projet.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    @salon = outil.root_recording
  end

  test "la loupe cherche dans le salon et mène au message, même ancien" do
    lignes = @salon.recordable.lines
    base = 30.days.ago
    @vieux = lignes.create!(creator: @ami, body: "Les poiriers arrivent à la Pépinière jeudi", created_at: base)
    120.times { |i| lignes.create!(creator: @ami, body: "bavardage #{i}", created_at: base + (i + 1).hours) }

    sign_in_as @user
    visit messagerie_salon_path(@salon)
    find("[data-testid=messagerie-recherche-canal]", wait: ATTENTE_SERVEUR).click

    find("[data-testid=messagerie-recherche-champ]", wait: ATTENTE_SERVEUR).fill_in(with: "pepiniere")
    assert_selector "[data-testid=messagerie-resultat]", count: 1, wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=messagerie-resultat-extrait] mark", text: "Pépinière"
    screenshot_responsive("messagerie-recherche")

    find("[data-testid=messagerie-resultat]").click
    assert_selector "[data-testid=messagerie-fenetre-ancienne]", wait: ATTENTE_SERVEUR
    ligne = find("#campfire_line_#{@vieux.id}", wait: ATTENTE_SERVEUR)
    # Amené à l'écran : la ligne est dans la partie visible du fil.
    assert_eventually(true) do
      page.evaluate_script(<<~JS)
        (() => {
          const l = document.getElementById("campfire_line_#{@vieux.id}").getBoundingClientRect()
          const f = document.getElementById("campfire_lines").getBoundingClientRect()
          return l.top >= f.top - 1 && l.bottom <= f.bottom + 1
        })()
      JS
    end
    assert ligne.visible?
    screenshot_responsive("messagerie-recherche-resultat")

    click_on I18n.t("messagerie.recherche.revenir_au_present")
    assert_no_selector "[data-testid=messagerie-fenetre-ancienne]", wait: ATTENTE_SERVEUR
    assert_no_selector "#campfire_line_#{@vieux.id}"
  end
end
