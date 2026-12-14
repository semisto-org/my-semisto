require "application_system_test_case"

# #772 — le lanceur AU NAVIGATEUR. Ce que l'intégration ne peut pas prouver : que
# les quatre cartes se replient proprement au téléphone, sans débordement
# horizontal du document.
class EverythingLauncherSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    @projet = Project.create!(hub: @hub, name: "Verger de Yvoir", kind: "circle", creator: @user)
    @projet.project_memberships.find_or_create_by!(user: @user)
    board = @projet.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    3.times { |i| Recording.compose!(bucket: @projet, creator: @user, parent: board,
                                     recordable: Message.new, title: "Point météo #{i}") }
  end

  test "le lanceur mène aux quatre écrans, et on en revient" do
    sign_in_as @user
    visit everything_path(ancienne: 1)
    assert_selector "[data-testid=everything-launcher] a", count: 4

    find("[data-testid=everything-card-messages]").click
    assert_selector "[data-testid=everything-screen][data-screen=messages]", wait: ATTENTE_SERVEUR
    assert_text "Point météo 0"

    # On remonte au lanceur par la barre permanente.
    find("[data-testid=perma-toolbar] a", text: I18n.t("nav.everything"), match: :first).click
    assert_selector "[data-testid=everything-launcher]", wait: ATTENTE_SERVEUR

    screenshot_responsive("772-lanceur")
  end

  test "au téléphone, les quatre cartes se replient sans déborder" do
    sign_in_as @user
    visit everything_path(ancienne: 1)

    en_mobile do |viewport|
      assert_equal 390, viewport, "le viewport doit vraiment faire 390 px, sinon la mesure ment"

      # Aucun débordement HORIZONTAL du document : c'est le défaut qu'une grille
      # figée aurait produit là où le relevé demande un flex qui se replie.
      debordement = page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
      assert debordement <= 0, "le document déborde de #{debordement} px à 390"

      # Et les quatre cartes sont empilées, chacune pleine largeur.
      largeurs = page.evaluate_script(<<~JS)
        Array.from(document.querySelectorAll('.tn-launch-card')).map(c => Math.round(c.getBoundingClientRect().width))
      JS
      assert_equal 4, largeurs.size
      assert largeurs.all? { |l| l <= 390 }, "une carte déborde : #{largeurs.inspect}"
      puts "SHOT mobile: #{page.save_screenshot(Rails.root.join("tmp/screenshots/772-lanceur-mobile.png").to_s)}"
    end
  end
end
