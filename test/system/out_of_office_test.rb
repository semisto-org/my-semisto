require "application_system_test_case"

# #823 — l'absence déclarée, VUE : le formulaire des préférences et la pastille
# que l'avatar porte partout. Les règles sont tenues par
# `test/integration/out_of_office_test.rb` ; ici on regarde, et c'est la capture
# jointe à la PR.
class OutOfOfficeSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
  end

  test "déclarer une absence depuis les préférences" do
    sign_in_as @user
    visit preferences_account_path

    assert_selector "[data-testid=account-away]", wait: ATTENTE_SERVEUR
    # `fill_in` sur un `<input type="date">` tape dans les sous-champs du
    # navigateur, dans SON ordre d'affichage (jj/mm/aaaa en français) : une chaîne
    # ISO y produit une date absurde. On pose donc la valeur, qui est ISO par
    # spécification, quelle que soit la locale d'affichage.
    poser_date("user_away_from", Date.current)
    poser_date("user_away_until", Date.current + 8)
    fill_in "user_away_message", with: "En congé, de retour le 4. Pour les urgences : Louis."
    bouton = find("[data-testid=account-away-submit]")
    # La barre du bas est fixée : sans ce recentrage, elle intercepte le clic.
    page.scroll_to(bouton, align: :center)
    bouton.click

    assert_selector "[data-testid=account-away-current]", wait: ATTENTE_SERVEUR
    assert_text "Absent·e du", wait: ATTENTE_SERVEUR
    screenshot_fullpage("823-absence-declaree")
  end

  private

  def poser_date(id, date)
    page.execute_script("document.getElementById('#{id}').value = '#{date.strftime("%Y-%m-%d")}'")
  end
end
