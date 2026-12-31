require "test_helper"

# Audit comptable 2026-10-20 (priorité 4) — gouvernance : mandats au conseil,
# registre UBO, registre des membres.
class BoardMandateTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @structure = Structure.default_for(@hub)
  end

  def mandate!(**attrs)
    @hub.board_mandates.create!({ structure: @structure, full_name: "Michael Brasseur", role: "president",
                                  starts_on: Date.new(2024, 6, 1) }.merge(attrs))
  end

  test "un mandat en cours, terminé, arrivé à terme" do
    today = Date.new(2026, 10, 20)
    running = mandate!(ends_on: Date.new(2030, 6, 1), published_on: Date.new(2024, 6, 20))
    ended = mandate!(full_name: "Ancien", ended_on: Date.new(2025, 3, 1))
    expired = mandate!(full_name: "Oublié", ends_on: Date.new(2026, 6, 1), published_on: Date.new(2024, 6, 20))
    assert running.current?(today)
    assert_not ended.current?(today)
    assert_not expired.current?(today)
    assert_equal [ running ], @hub.board_mandates.current(today).to_a
    assert_equal [ :expired ], expired.alerts(today)
    assert_empty ended.alerts(today)
  end

  test "les alertes : à publier après un mois, à renouveler dans les trois mois" do
    today = Date.new(2026, 10, 20)
    assert_equal [ :to_publish ], mandate!(starts_on: Date.new(2026, 9, 1)).alerts(today)
    assert_empty mandate!(full_name: "Récent", starts_on: Date.new(2026, 10, 10)).alerts(today), "un mois pour publier"
    assert_equal [ :expiring ], mandate!(full_name: "Bientôt", ends_on: Date.new(2026, 12, 31), published_on: Date.new(2024, 7, 1)).alerts(today)
  end

  test "le nom vient du membre, les dates se suivent, l'AG est de la même structure" do
    member = Member.create!(email: "ca@example.org", name: "Maëlle")
    MemberEnrollment.create!(member: member, hub: @hub, status: "active", joined_on: Date.new(2024, 1, 1))
    assert_equal "Maëlle", mandate!(full_name: "", member: member).full_name
    wrong = @hub.board_mandates.build(structure: @structure, full_name: "X", starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2025, 1, 1))
    assert_not wrong.valid?
    assert wrong.errors.of_kind?(:ends_on, :board_mandate_before_start)
    other = @hub.structures.create!(name: "Yggdrasil ASBL", vat_regime: "franchise")
    assembly = @hub.general_assemblies.create!(structure: other, held_on: Date.new(2024, 5, 1))
    assert_not @hub.board_mandates.build(structure: @structure, full_name: "Y", starts_on: Date.new(2024, 6, 1), appointed_by_assembly: assembly).valid?
  end

  test "un membre d'un autre hub ne peut pas être lié au mandat (ISC-204)" do
    stranger = Member.create!(email: "ailleurs@example.org", name: "Hors hub")
    mandate = @hub.board_mandates.build(structure: @structure, full_name: "", member: stranger, role: "president", starts_on: Date.new(2024, 6, 1))
    assert_not mandate.valid?
    assert mandate.errors.of_kind?(:member, :invalid)
  end

  test "le registre UBO : jamais, à jour, en retard, à mettre à jour après un changement au conseil" do
    today = Date.new(2026, 10, 20)
    assert_equal :never, @structure.ubo_status(today)
    @structure.update!(ubo_confirmed_on: Date.new(2026, 3, 1))
    mandate!(starts_on: Date.new(2024, 6, 1))
    assert_equal :ok, @structure.ubo_status(today)
    assert_equal Date.new(2027, 3, 1), @structure.ubo_due_on
    @structure.update!(ubo_confirmed_on: Date.new(2025, 3, 1))
    assert_equal :overdue, @structure.ubo_status(today)
    @structure.update!(ubo_confirmed_on: Date.new(2026, 3, 1))
    mandate!(full_name: "Nouvelle", role: "tresorier", starts_on: Date.new(2026, 6, 1))
    assert_equal :changed, @structure.ubo_status(today)
  end

  test "le registre des membres : les effectifs, admis à la date de leur passage, et leur sortie" do
    headcount = MemberEnrollment.enroll!(hub: @hub, email: "eff@example.org", name: "Zoé Effective", membership_type: "adherent", joined_on: Date.new(2023, 1, 1))
    headcount.change_type!("effectif", effective_on: Date.new(2024, 5, 1))
    headcount.member.update!(address: "Rue des Sources 4\n5530 Yvoir")
    exited = MemberEnrollment.enroll!(hub: @hub, email: "sorti@example.org", name: "Albert Sorti", membership_type: "effectif", joined_on: Date.new(2022, 2, 1))
    exited.update!(left_on: Date.new(2025, 12, 31), leave_reason: "demission")
    MemberEnrollment.enroll!(hub: @hub, email: "adh@example.org", name: "Adhérent", membership_type: "adherent")

    register = MembersRegister.new(@structure)
    names = register.rows.map(&:name)
    assert_includes names, "Zoé Effective"
    assert_includes names, "Albert Sorti"
    assert_not_includes names, "Adhérent"
    zoe = register.rows.find { |r| r.name == "Zoé Effective" }
    assert_equal Date.new(2024, 5, 1), zoe.admitted_on
    assert_not_includes register.current_rows.map(&:name), "Albert Sorti"
    assert_not_includes register.missing_address.map(&:name), "Zoé Effective"

    pdf = MembersRegisterPdf.new(@structure, on: Date.new(2026, 10, 20)).render
    assert pdf.start_with?("%PDF")
  end

  test "une sortie demande sa décision" do
    enrollment = MemberEnrollment.enroll!(hub: @hub, email: "x@example.org", name: "X", membership_type: "effectif")
    assert_not enrollment.update(left_on: Date.current)
    assert enrollment.errors.of_kind?(:leave_reason, :blank)
    assert_not enrollment.update(left_on: Date.current, leave_reason: "fâché")
  end
end
