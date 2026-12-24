require "test_helper"

# The budget of an Academy session (2026-12-24). The figures are those of the
# mock-up Michael approved: 10 registered, 18 targeted, 340 € incl. VAT at 21 %.
class AcademioSessionBudgetTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @session = academy!("Jardin-forêt pour les pros", vat_rate: 21, max_participants: 18)
    @list = @session.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
    @tariff = Recording.compose!(bucket: @session, creator: @admin, parent: @list,
                                 recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 34_000), title: "Plein tarif").recordable
    10.times { |i| register!("Personne#{i}") }
    @session.save_price_estimate!("participants" => 18, "margin_percent" => 30, "lines" => [
      cost("trainer", "Animation", "2", "480"), cost("meals", "Repas", "1", "30", per: "participant"),
      cost("mileage", "Déplacements", "400", "0,47"), cost("venue", "Salle", "1", "90"),
      cost("material", "Matériel", "1", "0", per: "participant")
    ])
    assert form.create(label: "Plants pour l'atelier", per: "session", quantity: "1", unit_euros: "150", due_on: "2027-03-01")
    spend!("Traiteur, acompte", 120, line: "Repas", settled: false)
    spend!("Location de la salle", 100, line: "Salle")
    spend!("Impression des supports", 42)
  end

  test "today's registrations: the figures of the approved mock-up" do
    s = budget.current
    assert_equal 10, s.count
    assert_equal 280_992, s.revenue_cents, "10 × 340 € without 21 % VAT"
    assert_equal [ 168_800, 26_200, 147_800, 174_000 ], [ s.planned_cents, s.real_cents, s.remaining_cents, s.final_cents ]
    assert_equal 280_992 - 174_000, s.result_cents
    assert_equal 3, budget.real_expenses_count
  end

  test "the target: per-participant costs and receipts follow" do
    s = budget.scenarios.last
    assert_equal [ :target, 18 ], [ s.key, s.count ]
    assert_equal 505_785, s.revenue_cents
    assert_equal [ 192_800, 171_800, 198_000 ], [ s.planned_cents, s.remaining_cents, s.final_cents ]
  end

  test "real replaces planned, never twice" do
    assert_equal [ "partial", 30_000, 12_000, 18_000 ], state_of("Repas")
    assert_equal [ "done", 9_000, 10_000, 0 ], state_of("Salle")
    assert_equal [ "unplanned", 0, 4_200, 0 ], state_of("Impression des supports")
    assert_equal [ "upcoming", 96_000, 0, 96_000 ], state_of("Animation")
    assert_nil row("Matériel"), "a preset left at zero is not a planned cost"
  end

  test "break-even: the first count whose receipts cover the final costs" do
    n = budget.break_even_count
    final = ->(count) { 96_000 + 18_800 + 15_000 + 10_000 + 4_200 + [ 3_000 * count, 12_000 ].max }
    assert_operator n * 28_099, :>=, final.(n)
    assert_operator (n - 1) * 28_099, :<, final.(n - 1)
  end

  test "planned costs stay out of the report, announced expenses too" do
    spend!("Dépense annoncée", 500, status: "planned")
    assert_equal 26_200, Academio::ActivityFinancialReport.for(@session).expenses_cents
    assert_equal [ "upcoming", 50_000, 0, 50_000 ], state_of("Dépense annoncée")
  end

  test "an announced expense that points at a planned cost is not added to it" do
    before = budget.current.final_cents
    spend!("Animation annoncée", 960, line: "Animation", status: "planned")
    assert_equal before, budget.current.final_cents
  end

  test "removing a line leaves its expense, now unplanned" do
    form.destroy(line_id("Salle"))
    assert_equal "unplanned", row("Location de la salle").state
    assert_nil row("Salle")
  end

  test "the calculator keeps the details and the ids it does not know" do
    plants = line_id("Plants pour l'atelier")
    @session.reload.save_price_estimate!("participants" => 18, "margin_percent" => 20, "lines" => [
      cost("other", "Plants pour l'atelier", "2", "80"), cost("venue", "Grande salle", "1", "95").merge("id" => line_id("Salle"))
    ])
    line = @session.reload.price_estimate_view.lines.first
    assert_equal [ plants, Date.new(2027, 3, 1), 16_000 ], [ line.id, line.due_on, line.total_cents ]
    assert_equal [ "done", 10_000 ], state_of("Grande salle").values_at(0, 2)
  end

  test "a session that follows its type's model gets its own copy when an expense points at it" do
    type = @hub.training_types.create!(name: "Formation pro", cost_model: { "lines" => [ cost("venue", "Salle", "1", "90") ] })
    @session.update!(price_estimate: {}, training_type: type)
    spend!("Autre salle", 80, line: "Salle")
    assert @session.reload.price_estimate.present?
    type.update!(cost_model: {})
    assert_equal "done", row("Salle").state
  end

  test "an expense cannot point at the cost of another session" do
    allocation = ExpenseAllocation.new(project: academy!("Autre session"), amount_cents: 100, budget_line_id: line_id("Plants pour l'atelier"))
    allocation.valid?
    assert allocation.errors.added?(:budget_line_id, :invalid)
  end

  test "moving an expense to another project forgets the planned cost" do
    allocation = ExpenseAllocation.where(project: @session).where.not(budget_line_id: nil).first
    allocation.update!(project: academy!("Autre session"))
    assert_nil allocation.reload.budget_line_id
  end

  test "an empty preset takes the amount of the cost added under its name" do
    assert form.create(label: "matériel", per: "session", quantity: "1", unit_euros: "25")
    assert_equal [ "material" ], @session.reload.price_estimate_view.lines.select { |l| l.label.casecmp?("matériel") }.map(&:kind)
  end

  test "an unreadable amount is refused, never read as zero" do
    f = form
    assert_not f.create(label: "", per: "session", quantity: "x", unit_euros: "0")
    assert_equal %i[label quantity unit_euros], f.errors.keys
  end

  test "the forecast treasury counts what remains of a dated cost" do
    travel_to Date.new(2027, 1, 15) do
      assert_equal [ [ 15_000, Date.new(2027, 3, 1) ] ], treasury_plants.map { |i| [ i.amount_cents, i.due_on ] }
      spend!("Plants reçus", 162, line: "Plants pour l'atelier")
      assert_empty treasury_plants
    end
  end

  private

  def academy!(name, **attributes)
    Project.create!(hub: @hub, name: name, kind: "academy", creator: @admin, access: "all_access", **attributes)
  end

  def cost(kind, label, quantity, euros, per: "session")
    { "kind" => kind, "label" => label, "per" => per, "quantity" => quantity, "unit_euros" => euros }
  end

  def register!(name)
    contact = @hub.contacts.create!(kind: "person", first_name: name, last_name: "Exemple", email: "#{name.downcase}@exemple.org")
    Recording.compose!(bucket: @session, creator: @admin, parent: @list, title: name,
                       recordable: Participant.new(contact: contact, status: "confirmed", source: "manual", participant_category: @tariff))
  end

  def spend!(name, euros, line: nil, settled: true, status: "paid")
    allocation = { project_id: @session.id, amount_euros: euros.to_s, budget_line_id: (line_id(line) if line), budget_line_settled: settled }
    @hub.expenses.create!(name: name, amount_excl_vat_euros: euros.to_s, vat_rate: "21", payment_type: "bank_transfer", status: status,
                          invoice_date: Date.new(2026, 12, 1), allocations_attributes: [ allocation ])
  end

  def form = Academio::BudgetLineForm.new(@session.reload)
  def line_id(label) = @session.reload.price_estimate_view.lines.find { |l| l.label == label }.id
  def budget = Academio::SessionBudget.new(Project.find(@session.id))
  def row(label) = budget.current.rows.find { |r| r.label == label }
  def state_of(label) = row(label).then { |r| [ r.state, r.planned_cents, r.real_cents, r.remaining_cents ] }
  def treasury_plants = Financio::Treasury.new(Financio::Scope.new(hub: @hub)).planned.select { |i| i.document.name.include?("Plants") }
end
