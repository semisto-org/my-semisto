require "test_helper"

# RÈGLE MÉTIER (Michael, 2026-08-13) — « Un client du Design Labs devient en
# réalité membre pour un an à titre gratuit à dater de l'émission de sa première
# facture. »
#
# Ce banc tient les quatre choses qui font qu'une règle métier automatisée ne se
# retourne pas contre son auteur : elle se déclenche au bon moment (la facture,
# pas le devis), elle date juste (le jour de la facture, pas celui du script),
# elle ne se déclenche qu'une fois, et elle n'écrase rien à quelqu'un qui est
# déjà membre.
class DesignClientMembershipTest < ActionDispatch::IntegrationTest
  # Les tâches rake ne sont pas chargées par le banc : on les charge une fois.
  def self.load_rake_tasks
    return if defined?(@rake_loaded)
    Rails.application.load_tasks
    @rake_loaded = true
  end

  setup do
    self.class.load_rake_tasks
    @hub = hubs(:wallonie)
    @user = users(:one)
    @structure = Structure.default_for(@hub) || @hub.structures.create!(name: "Semisto ASBL", default: true)
    @design = Project.create!(hub: @hub, name: "Les Griants", kind: "design", creator: @user, access: "all_access")
    @contact = @hub.contacts.create!(kind: "person", first_name: "Claire", last_name: "Desmet",
                                     email: "claire@example.org")
    ProjectHolder.create!(project: @design, contact: @contact, primary: true)
  end

  def facture(status: "confirmed", on: Date.current, project: @design, amount: 250_000)
    Revenue.create!(hub: @hub, project: project, structure: @structure, name: "Facture d'acompte",
                    date: on, status: status, payment_method: "bank_transfer",
                    vat_rate: "21", amount_excl_vat_cents: amount, category: "Prestation de design")
  end

  test "a billed design client becomes an adherent member for one year, free of charge" do
    emise_le = Date.new(2026, 3, 12)

    assert_difference -> { MemberEnrollment.count }, 1 do
      facture(on: emise_le)
    end

    member = Member.find_by(email: "claire@example.org")
    enrollment = member.member_enrollments.find_by(hub: @hub)
    assert_equal "adherent", enrollment.membership_type
    assert_equal emise_le, enrollment.joined_on, "l'année court depuis la FACTURE, pas depuis aujourd'hui"
    assert_equal @structure.id, enrollment.structure_id, "on adhère à l'ASBL qui a facturé"

    fee = enrollment.membership_fees.sole
    assert_equal "offered_design_client", fee.source
    assert_equal 0, fee.amount_cents
    assert_equal "paid", fee.status
    assert_equal emise_le, fee.starts_on
    assert_equal emise_le + 1.year - 1.day, fee.ends_on
    assert enrollment.in_good_standing?(emise_le + 300)
    assert_not enrollment.in_good_standing?(emise_le + 400)
  end

  test "the contact is linked to the member, and the welcome mail goes out" do
    assert_enqueued_emails 1 do
      facture
    end

    assert_equal Member.find_by(email: "claire@example.org").id, @contact.reload.member_id
  end

  test "a draft revenue is an intention, not an invoice" do
    assert_no_difference -> { MemberEnrollment.count } do
      facture(status: "draft")
    end
  end

  test "confirming a draft later grants the membership then" do
    revenue = facture(status: "draft")

    assert_difference -> { MemberEnrollment.count }, 1 do
      revenue.update!(status: "confirmed")
    end
  end

  test "the second invoice changes nothing — it is the FIRST that counts" do
    facture(on: Date.new(2026, 3, 12))

    assert_no_difference -> { MemberEnrollment.count } do
      facture(on: Date.new(2026, 6, 30))
    end
    assert_equal Date.new(2026, 3, 12),
                 Member.find_by(email: "claire@example.org").member_enrollments.sole.joined_on
  end

  test "an existing member keeps his own membership untouched" do
    member = Member.for_email!("claire@example.org", name: "Claire Desmet")
    enrollment = @hub.member_enrollments.create!(member: member, membership_type: "effectif",
                                                 joined_on: Date.new(2024, 1, 1), structure: @structure)
    enrollment.membership_fees.create!(hub: @hub, structure: @structure, source: "paid_online",
                                       status: "paid", amount_cents: 4_000,
                                       starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31))

    assert_no_difference -> { MembershipFee.count } do
      facture
    end
    assert_equal "effectif", enrollment.reload.membership_type, "on n'adhère pas quelqu'un qui adhère déjà"
  end

  test "a revenue that is not a design project's grants nothing" do
    academy = Project.create!(hub: @hub, name: "Formation sol vivant", kind: "academy", creator: @user)

    assert_no_difference -> { MemberEnrollment.count } do
      facture(project: academy)
    end
  end

  test "a design project without a holder grants nothing, and does not blow up" do
    ProjectHolder.where(project: @design).destroy_all

    assert_no_difference -> { MemberEnrollment.count } do
      revenue = facture
      assert_predicate revenue, :persisted?, "la compta passe d'abord"
    end
  end

  test "the offered year is distinguishable from a paid one" do
    facture
    fee = Member.find_by(email: "claire@example.org").member_enrollments.sole.membership_fees.sole
    enrollment = fee.member_enrollment

    assert fee.offered?
    assert_not enrollment.coverage_paid?, "le renouvellement 2027 doit pouvoir trancher (#413)"
    assert_equal :offered, enrollment.fee_status(fee.starts_on + 1)
  end

  test "the backfill catches the gardens billed before the rule existed" do
    revenue = facture(status: "confirmed", on: Date.new(2025, 9, 1))
    Member.find_by(email: "claire@example.org").member_enrollments.destroy_all

    # Simulation : rien n'est écrit.
    assert_no_difference -> { MemberEnrollment.count } do
      capture_io { Rake::Task["conceptio:design_client_memberships"].execute }
    end

    ENV["APPLY"] = "1"
    assert_difference -> { MemberEnrollment.count }, 1 do
      assert_no_enqueued_emails do # pas de « bienvenue » deux ans après le chantier
        capture_io { Rake::Task["conceptio:design_client_memberships"].execute }
      end
    end
    assert_equal revenue.date, Member.find_by(email: "claire@example.org").member_enrollments.sole.joined_on
  ensure
    ENV.delete("APPLY")
  end

  # ── L'effet de bord voulu : le portail ───────────────────────────────────
  test "once billed, the client stops being a holder-only visitor" do
    # Le rapprochement contact ↔ membre est ce que fait l'envoi du devis.
    member = ProjectHolder.find_by(project: @design).ensure_member!
    assert_not member.asbl_member?
    assert member.design_holder?, "avant la facture, il entre par la porte du porteur"

    facture

    assert member.reload.asbl_member?, "après la facture, c'est un membre à part entière"
  end
end
