require "application_system_test_case"

# LA CLÔTURE DU BILAN (2026-10-07), le parcours réel : l'admin ouvre le Bilan
# d'une formation, lit l'estimation du pot commun, clôture (la confirmation
# Turbo dit ce qui sera figé), et la section passe en « clôturé ».
class PotCommunSystemTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    @hub = hubs(:wallonie)
    @admin.memberships.where.not(hub_id: @hub.id).delete_all
    @hub.ensure_default_poles!
    academy = @hub.poles.find_by!(canonical_key: "academy")
    @hub.contribution_rules.create!(pole: academy, rate_percent: 50, effective_from: Date.new(2026, 10, 8))

    @activity = Project.create!(hub: @hub, name: "Forêt-jardin d'automne", kind: "academy", creator: @admin,
                                access: "all_access", starts_on: Date.new(2026, 11, 14))
    @activity.project_memberships.find_or_create_by!(user: @admin)
    @list = @activity.install_tool!(kind: "participant_list", creator: @admin).root_recording
    tarif = Recording.compose!(bucket: @activity, creator: @admin, parent: @list,
      recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 30_000), title: "Plein tarif").recordable
    %w[Ada Bruno Chloé Daniel].each do |prenom|
      contact = @hub.contacts.create!(kind: "person", first_name: prenom, last_name: "Martin",
                                      email: "#{prenom.parameterize}@example.com")
      rec = Recording.compose!(bucket: @activity, creator: @admin, parent: @list,
        recordable: Participant.new(contact: contact, status: "confirmed", source: "manual", participant_category: tarif),
        title: contact.display_name)
      rec.recordable.payments.create!(amount_cents: 30_000, status: "paid", kind: "full", paid_at: Time.zone.local(2026, 11, 1, 10))
    end
    @hub.expenses.create!(name: "Location de la salle", amount_excl_vat_euros: "250", vat_rate: "0",
                          payment_type: "bank_transfer", status: "paid", category: "Logistique",
                          invoice_date: Date.new(2026, 11, 15), project: @activity)
    @hub.expenses.create!(name: "Formateur invité", amount_excl_vat_euros: "350", vat_rate: "0",
                          payment_type: "bank_transfer", status: "paid", invoice_date: Date.new(2026, 11, 16), project: @activity)
    # net = 1 200 − 600 = 600 € → 300 € au pot commun, 300 € au pot Academy.
  end

  test "l'admin clôture le bilan : l'estimation devient le montant figé" do
    sign_in_as @admin
    visit participant_list_finances_path(@list)

    assert_selector "[data-testid=training-finances-contribution][data-status=open]", wait: ATTENTE_SERVEUR
    assert_equal "300,00 €", find("[data-testid=contribution-common-pot]").text
    screenshot_fullpage("pot-commun-estimation")

    # La confirmation Turbo dit ce qui sera figé. `window.confirm` ne s'ouvre pas
    # de façon fiable en headless sur un clic scripté (cf. admin_deletes_chat_line_test) :
    # on lit son texte sur le formulaire, puis on l'accepte d'office.
    assert_match(/300,00 € au pot commun/, find("form:has([data-testid=contribution-close])")["data-turbo-confirm"])
    page.execute_script("window.confirm = () => true")
    js_click "[data-testid=contribution-close]"

    assert_selector "[data-testid=training-finances-contribution][data-status=closed]", wait: ATTENTE_SERVEUR
    assert_equal "300,00 €", find("[data-testid=contribution-common-pot]").text
    attendre_en_base! { @activity.reload.contribution_closing }
    screenshot_fullpage("pot-commun-cloture")
  end
end
