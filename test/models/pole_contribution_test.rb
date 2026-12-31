require "test_helper"

# LA CONTRIBUTION DES PÔLES AU POT COMMUN (2026-10-07, décisions Michael) :
#   1. Academy : 50 % du bénéfice net au pot commun, 50 % au pot Academy ;
#   2. on CLÔTURE le bilan, ce qui fige le montant (un admin peut rouvrir) ;
#   3. une perte ne se partage pas : 0 au pot commun ;
#   4. les pots sont des soldes suivis dans Terranova (somme des clôtures) ;
#   5. une règle par pôle (base + taux + date d'effet) ;
#   6. la règle vaut pour les activités dont la PREMIÈRE SÉANCE suit sa date.
class PoleContributionTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)  # admin de wallonie
    @member = users(:two) # simple membre, sans grant
    @hub.ensure_default_poles!
    @academy = @hub.poles.find_by!(canonical_key: "academy")
    @rule = @hub.contribution_rules.create!(pole: @academy, rate_percent: 50, effective_from: Date.new(2026, 10, 8))
    @activity = activity!("Taille douce", starts_on: Date.new(2026, 11, 14))
  end

  test "la règle Academy partage le bénéfice net 50/50 entre le pot commun et le pot Academy" do
    c = PoleContribution.for(@activity, net_cents: 70_001)
    assert c.applicable?
    assert_not c.closed?
    assert_equal @academy, c.pole, "une activité Academy sans pôle posé est rattachée au pôle Academy"
    assert_equal 50, c.rate_percent
    assert_equal 35_001, c.common_pot_cents # l'arrondi va au pot commun, et rien ne se perd
    assert_equal 35_000, c.pole_pot_cents
    assert_equal 70_001, c.common_pot_cents + c.pole_pot_cents
  end

  test "une perte ne se partage pas : rien au pot commun, toute la perte au pot du pôle" do
    c = PoleContribution.for(@activity, net_cents: -12_000)
    assert_equal 0, c.common_pot_cents
    assert_equal(-12_000, c.pole_pot_cents)
  end

  test "la règle se choisit à la PREMIÈRE SÉANCE : une activité commencée avant la date d'effet est hors règle" do
    before = activity!("Greffe d'automne", starts_on: Date.new(2026, 12, 1))
    # La première séance (active, non annulée) prime sur la date de début.
    class_session!(before, Time.zone.local(2026, 10, 3, 9))
    assert_not PoleContribution.for(before, net_cents: 50_000).applicable?

    # Une séance ANNULÉE ne compte pas : la première séance réelle est en novembre.
    cancelled = activity!("Taille d'été", starts_on: nil)
    class_session!(cancelled, Time.zone.local(2026, 10, 1, 9)).update!(cancelled_at: Time.current)
    class_session!(cancelled, Time.zone.local(2026, 11, 2, 9))
    assert PoleContribution.for(cancelled, net_cents: 50_000).applicable?

    without_date = activity!("À planifier", starts_on: nil)
    assert_not PoleContribution.for(without_date, net_cents: 50_000).applicable?, "sans date, on ne sait pas quelle règle vaut"
  end

  test "une règle plus récente gouverne les activités d'après sa date, pas celles d'avant" do
    @hub.contribution_rules.create!(pole: @academy, rate_percent: 30, effective_from: Date.new(2027, 1, 1))
    assert_equal 50, PoleContribution.for(@activity, net_cents: 10_000).rate_percent
    later = activity!("Printemps 2027", starts_on: Date.new(2027, 3, 1))
    assert_equal 30, PoleContribution.for(later, net_cents: 10_000).rate_percent
  end

  test "un pôle sans règle ne verse rien" do
    design = @hub.poles.find_by!(canonical_key: "design_lab")
    project = Project.create!(hub: @hub, name: "Jardin de l'école", kind: "academy", creator: @admin,
                             pole: design, starts_on: Date.new(2026, 11, 1))
    assert_not PoleContribution.for(project, net_cents: 10_000).applicable?
  end

  test "la clôture FIGE le partage ; le bilan qui bouge ensuite donne un écart, pas un recompte" do
    c = PoleContribution.for(@activity, net_cents: 80_000)
    c.close!(by: @admin)
    closing = @activity.reload.contribution_closing
    assert_equal [ 80_000, 40_000, 40_000, 50 ],
                 [ closing.net_cents, closing.common_pot_cents, closing.pole_pot_cents, closing.rate_percent ]

    later = PoleContribution.for(@activity, net_cents: 70_000) # une dépense de 100 € saisie après coup
    assert later.closed?
    assert_equal 40_000, later.common_pot_cents
    assert_equal(-10_000, later.drift_cents)

    assert_raises(PoleContribution::AlreadyClosed) { later.close!(by: @admin) }

    later.reopen!
    reopened = PoleContribution.for(@activity, net_cents: 70_000)
    assert_not reopened.closed?
    assert_equal 35_000, reopened.common_pot_cents
  end

  test "clôturer : admin ou grant academio/administratio ; rouvrir : admin seulement" do
    c = PoleContribution.for(@activity, net_cents: 10_000)
    assert c.closable_by?(@admin, @hub)
    assert_not c.closable_by?(@member, @hub)

    InterfaceGrant.create!(user: @member, hub: @hub, interface: "academio", granted_by: @admin)
    assert c.closable_by?(@member.reload, @hub)

    c.close!(by: @member)
    assert_not c.closable_by?(@admin, @hub), "un bilan clôturé ne se clôture pas deux fois"
    assert c.reopenable_by?(@admin, @hub)
    assert_not c.reopenable_by?(@member, @hub)
  end

  test "les pots sont la somme des clôtures, par pôle et pour le pot commun" do
    PoleContribution.for(@activity, net_cents: 80_000).close!(by: @admin)
    loss = activity!("Stage annulé à moitié", starts_on: Date.new(2026, 10, 20))
    PoleContribution.for(loss, net_cents: -5_000).close!(by: @admin)

    pots = ContributionPots.new(@hub)
    assert_equal 40_000, pots.common_cents
    assert_equal 2, pots.count
    assert_equal [ [ @academy, 35_000, 2 ] ], pots.pole_pots.map { |p| [ p.pole, p.cents, p.count ] }

    assert_equal 0, ContributionPots.new(@hub, range: Date.new(2020, 1, 1)..Date.new(2020, 12, 31)).count
  end

  test "une règle qui a servi une clôture ne se retire plus" do
    PoleContribution.for(@activity, net_cents: 10_000).close!(by: @admin)
    assert_not @rule.destroy
    assert ContributionRule.exists?(@rule.id)
  end

  test "une règle refuse un taux hors 0–100 et un pôle d'un autre hub" do
    assert_not @hub.contribution_rules.new(pole: @academy, rate_percent: 120, effective_from: Date.new(2027, 1, 1)).valid?
    elsewhere = hubs(:catalunya).poles.create!(label: "Academy")
    assert_not @hub.contribution_rules.new(pole: elsewhere, rate_percent: 50, effective_from: Date.new(2027, 1, 1)).valid?
  end

  private

  def activity!(name, starts_on:)
    Project.create!(hub: @hub, name: name, kind: "academy", creator: @admin, starts_on: starts_on)
  end

  def class_session!(activity, starts_at)
    Recording.compose!(bucket: activity, creator: @admin, recordable: ScheduleEntry.new(starts_at: starts_at)).recordable
  end
end
