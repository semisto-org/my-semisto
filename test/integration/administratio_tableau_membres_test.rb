require "test_helper"

# 2026-11-01 (Michael) — les membres « façon Airtable » : colonnes retenues par
# personne, cotisations à régler totalisées en pied, sans pagination ; la fiche
# s'ouvre dans le panneau, le type, la cotisation et le registre s'y gèrent ;
# la date d'adhésion et le domicile se corrigent en ligne.
class AdministratioTableauMembresTest < ActionDispatch::IntegrationTest
  STREAM = { "Accept" => "text/vnd.turbo-stream.html, text/html" }.freeze
  FRAME = { "Turbo-Frame" => "document_modal" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  def membre(email, montant: nil)
    enrollment = MemberEnrollment.create!(member: Member.create!(email: email, name: email.split("@").first.capitalize, locale: "fr"),
                                          hub: @hub, status: "active", joined_on: Date.new(2026, 3, 1))
    if montant
      enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
                                         amount_cents: montant, source: "paid_online", status: "pending")
    end
    enrollment
  end

  test "tous les membres, cotisations à régler en pied, colonnes retenues" do
    membre("anna@example.com", montant: 20_00)
    membre("bob@example.com", montant: 35_00)
    get administratio_members_path
    assert_response :success
    assert_select "[data-testid=members-table] [data-testid=member-row]", @hub.member_enrollments.count
    assert_select "[data-testid=members-footer-fee_due]", text: /55,00/
    assert_select "nav[aria-label=pagination], [data-testid=pagination]", count: 0

    patch administratio_table_columns_path("members"), params: { order: %w[fee member], hidden: %w[member type] }, as: :json
    assert_response :no_content
    assert_equal %w[type], @user.reload.view_preference("administratio:columns:members")["hidden"]
  end

  test "la fiche s'ouvre dans le panneau ; hors panneau, la liste la rouvre" do
    e = membre("carla@example.com", montant: 20_00)
    get administratio_member_path(e)
    assert_redirected_to administratio_members_path(piece: e.id)
    get administratio_member_path(e), headers: FRAME
    assert_select "turbo-frame#document_modal [data-testid=member-drawer] [data-testid=member-facts]"
    assert_select "[data-testid=member-fees] li", 1
    assert_select "[data-testid=mark-fee-paid]"
  end

  test "type, cotisation et registre se gèrent dans le panneau" do
    e = membre("dora@example.com", montant: 20_00)
    get edit_type_administratio_member_path(e), headers: FRAME
    assert_select "[data-testid=member-type-drawer] [data-testid=change-type-form]"
    patch change_type_administratio_member_path(e), params: { member_enrollment: { membership_type: "effectif", effective_on: "2026-10-01" } },
                                                    headers: FRAME.merge(STREAM)
    assert_response :success
    assert_equal "effectif", e.reload.membership_type
    assert_match %(target="#{ActionView::RecordIdentifier.dom_id(e, :rangee)}"), response.body
    assert_match "member-drawer-saved", response.body

    get edit_fee_administratio_member_path(e), headers: FRAME
    assert_select "[data-testid=member-fee-drawer] [data-testid=mark-fee-paid-form]"
    patch mark_fee_paid_administratio_member_path(e), params: { membership_fee: { paid_on: "2026-10-15" } }, headers: FRAME.merge(STREAM)
    assert_response :success
    assert_equal "paid", e.membership_fees.sole.status

    get edit_registry_administratio_member_path(e), headers: FRAME
    assert_select "[data-testid=member-registry-drawer] [data-testid=registry-form]"
    patch update_registry_administratio_member_path(e), params: { member_enrollment: { address: "Rue des Sources 4, 5530 Yvoir", left_on: "" } },
                                                        headers: FRAME.merge(STREAM)
    assert_response :success
    assert_equal "Rue des Sources 4, 5530 Yvoir", e.member.reload.address
  end

  test "en ligne : date d'adhésion et domicile, avec leurs refus" do
    e = membre("emile@example.com")
    patch champ_administratio_member_path(e), params: { field: "joined_on", value: "2025-09-20" }, headers: STREAM
    assert_response :success
    assert_equal Date.new(2025, 9, 20), e.reload.joined_on
    patch champ_administratio_member_path(e), params: { field: "address", value: " Place 1, Namur " }, headers: STREAM
    assert_response :success
    assert_equal "Place 1, Namur", e.member.reload.address

    patch champ_administratio_member_path(e), params: { field: "joined_on", value: "hier" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_select "[data-testid=cellule-erreur]", text: /Membre depuis/
    e.member.update!(address: "Rue 1\n5000 Namur")
    patch champ_administratio_member_path(e), params: { field: "address", value: "Ailleurs" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_equal "Rue 1\n5000 Namur", e.member.reload.address
    patch champ_administratio_member_path(e), params: { field: "membership_type", value: "effectif" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_equal Date.new(2025, 9, 20), e.reload.joined_on
  end
end
