require "application_system_test_case"

# Academio — bilan financier. Rendu + capture PR.
class AcademioFinancesTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
    type = @hub.training_types.create!(name: "Stage d'initiation", color: "#22C55E")
    type2 = @hub.training_types.create!(name: "Cycle long", color: "#EF4444")
    seed_activity("Initiation forêt-jardin", type, paid: 48_000, expenses: 12_000, revenue: 5_000)
    seed_activity("Cycle annuel de conception", type2, paid: 120_000, expenses: 95_000, revenue: 30_000)
  end

  def seed_activity(name, type, paid:, expenses:, revenue:)
    act = Project.create!(hub: @hub, name: name, kind: "academy", academy_status: "confirmed",
      registration_mode: "open", creator: @user, training_type: type)
    act.project_memberships.create!(user: @user)
    list = act.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: name.split.first, email: "#{name.parameterize}@example.com")
    p = Recording.compose!(bucket: act, creator: @user, parent: list,
      recordable: Participant.new(contact: contact, status: "registered", source: "form")).recordable
    p.payments.create!(amount_cents: paid, status: "paid", kind: "full")
    @hub.expenses.create!(name: "Frais #{name}", amount_excl_vat_euros: (expenses / 100.0).to_s, vat_rate: "0", payment_type: "bank_transfer", status: "paid", project: act)
    @hub.revenues.create!(name: "Subside #{name}", amount_excl_vat_euros: (revenue / 100.0).to_s, vat_rate: "0", payment_method: "bank_transfer", status: "received", project: act)
  end

  test "le bilan financier rend les totaux, le par-type et le par-activité" do
    sign_in_as @user
    visit academio_finances_path
    assert_selector "[data-testid=finances-totals]"
    assert_selector "[data-testid=finances-by-type]"
    assert_selector "[data-testid=finances-by-activity]"
    assert_selector "[data-testid=academio-subtab-finances][aria-current=page]"
    assert_text "Initiation forêt-jardin"
    assert_text "Cycle long"
    screenshot_responsive("academio-bilan-financier")
  end
end
