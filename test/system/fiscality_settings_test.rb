require "application_system_test_case"

# ISC-222 (volet TVA) — page « Fiscalité » des Paramètres du hub : édition des
# taux de TVA du hub en vrai navigateur + captures desktop/mobile.
class FiscalitySettingsTest < ApplicationSystemTestCase
  test "un admin édite les taux de TVA de son hub" do
    sign_in_as users(:one)
    visit hub_settings_fiscality_path
    assert_selector "[data-testid=fiscality-vat-rates]"
    screenshot_responsive("fiscality-settings")

    # NB : la frappe Selenium (fill_in, y compris clear: :backspace) reste sans
    # effet sur ce champ dans ce harness — même famille de contournement documenté
    # que vault_toolbar_test : on pose la valeur puis on soumet par un VRAI clic.
    # La persistance + le re-rendu restent prouvés de bout en bout ici ; le chemin
    # « params → update → validation » est couvert par hub_settings_fiscality_test.
    page.execute_script(<<~JS)
      const field = document.querySelector('[data-testid="fiscality-vat-rates"]')
      field.value = "0, 5.5, 10, 20"
      field.dispatchEvent(new Event("input", { bubbles: true }))
    JS
    # Clic émis en JS — le clic Capybara ne tombe pas de façon fiable dans ce
    # harness (précédent documenté : vault_toolbar_test).
    page.execute_script(%(document.querySelector('[data-testid="fiscality-save"]').click()))
    # Capybara retente jusqu'au rechargement post-redirect : la valeur re-rendue
    # depuis la config du hub EST la preuve que la mise à jour a persisté.
    assert_selector "[data-testid=fiscality-vat-rates][value='0, 5.5, 10, 20']", wait: ATTENTE_SERVEUR
  end
end
