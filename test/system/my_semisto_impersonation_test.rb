require "application_system_test_case"

# ISC-210.3 — le bouton « Ouvrir My Semisto en tant que … » sur la fiche contact
# Contacto, pour un admin du hub. Capture desktop pour la PR (Directrice Artistique).
class MySemistoImpersonationSystemTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one) # admin de ses hubs
    @hub   = @admin.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @admin, interface: "contacto", hub: @hub)
    @contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin",
                                     email: "lea@example.com", member: members(:one_member))
  end

  test "un admin voit le bouton d'impersonation My Semisto sur la fiche contact" do
    sign_in_as @admin
    visit contacto_contact_path(@contact)
    assert_selector "h1", text: "Léa MARTIN"
    assert_button I18n.t("ui.impersonate_my_semisto", name: "Léa")

    # Capture desktop uniquement (action réservée admin, desktop).
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    page.save_screenshot(dir.join("my-semisto-impersonation-desktop.png").to_s)
  end
end
