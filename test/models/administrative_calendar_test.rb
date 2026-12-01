require "test_helper"

# 2026-10-29 — l'échéancier administratif : les obligations dépendent de la
# structure, l'état se déduit des données, une coche ou un « sans objet » posé à
# la main complète ce que les données ne savent pas.
class AdministrativeCalendarTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @semisto = structures(:semisto_asbl)
    @yggdrasil = structures(:yggdrasil)
    @today = Date.new(2026, 10, 29)
  end

  def calendar(structure = @semisto, year = 2026) = AdministrativeCalendar.new(structure, year, today: @today)
  def item(cal, key, period = "") = cal.items.find { |i| i.key == key && i.period == period }

  test "a VAT-liable structure has four VAT returns and a client listing, a franchise structure none" do
    keys = calendar.items.map(&:key)
    assert_equal %w[T1 T2 T3 T4], calendar.items.select { |i| i.key == "vat_return" }.map(&:period)
    assert_includes keys, "client_listing"
    assert_equal Date.new(2026, 4, 25), item(calendar, "vat_return", "T1").due_on
    assert_equal Date.new(2027, 3, 31), item(calendar, "client_listing").due_on

    franchise = calendar(@yggdrasil)
    refute franchise.vat_liable?
    assert_empty franchise.items.map(&:key) & AdministrativeCalendar::VAT_KEYS
    assert_includes franchise.items.map(&:key), "general_assembly"
  end

  test "items come in date order and late, soon and todo depend on today" do
    dates = calendar.items.map(&:due_on).compact
    assert_equal dates.sort, dates
    assert_equal :late, item(calendar, "vat_return", "T3").state # 25/10/2026
    assert_equal :todo, item(calendar, "vat_return", "T4").state # 25/01/2027
    assert_equal :soon, AdministrativeCalendar.new(@semisto, 2026, today: Date.new(2027, 1, 10)).then { |c| item(c, "vat_return", "T4").state }
  end

  test "a recorded VAT filing makes the quarter done, from the data" do
    VatDeclaration.create!(hub: @hub, structure: @semisto, year: 2026, quarter: 3, filed_on: Date.new(2026, 10, 20), paid_on: Date.new(2026, 10, 21))
    t3 = item(calendar, "vat_return", "T3")
    assert_equal :done, t3.state
    assert_equal :data, t3.source
    assert_equal Date.new(2026, 10, 20), t3.done_on
    assert_match "21/10/2026", t3.detail
  end

  test "the AG approval and the filing date of the fiscal year are read from it" do
    fy = FiscalYear.create!(hub: @hub, structure: @semisto, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    assembly = @hub.general_assemblies.create!(structure: @semisto, held_on: Date.new(2026, 6, 10))
    fy.update_columns(status: "closed", closed_at: Time.zone.local(2026, 5, 2), approved_by_assembly_id: assembly.id,
                      discharge_granted: true, filed_on: Date.new(2026, 6, 30))
    cal = calendar(@semisto, 2025)
    assert_equal :done, item(cal, "close_fiscal_year").state
    ag = item(cal, "general_assembly")
    assert_equal [ :done, Date.new(2026, 6, 10), Date.new(2026, 6, 30) ], [ ag.state, ag.done_on, ag.due_on ]
    filing = item(cal, "accounts_filing")
    assert_equal :done, filing.state
    assert_equal Date.new(2026, 7, 10), filing.due_on # 30 jours après l'AG, avant le 31/07
  end

  test "board publication is not applicable without a change, due 30 days after a nomination" do
    assert_equal :not_applicable, item(calendar, "board_publication").state
    mandate = BoardMandate.create!(hub: @hub, structure: @semisto, full_name: "Ada Lovelace", role: "administrateur", starts_on: Date.new(2026, 3, 1))
    pub = item(calendar, "board_publication")
    assert_equal [ :late, Date.new(2026, 3, 31) ], [ pub.state, pub.due_on ]
    mandate.update!(published_on: Date.new(2026, 3, 20))
    assert_equal :done, item(calendar, "board_publication").state
  end

  test "a manual check, a not applicable for the year, and an exclusion for the structure" do
    AdministrativeDeadline.create!(hub: @hub, structure: @semisto, key: "client_listing", year: 2026, status: "done", done_on: Date.new(2027, 3, 2))
    listing = item(calendar, "client_listing")
    assert_equal [ :done, :manual, Date.new(2027, 3, 2) ], [ listing.state, listing.source, listing.done_on ]

    AdministrativeDeadline.create!(hub: @hub, structure: @semisto, key: "legal_entities_tax", year: 2026, status: "not_applicable")
    assert_equal :not_applicable, item(calendar, "legal_entities_tax").state

    AdministrativeDeadline.create!(hub: @hub, structure: @semisto, key: "patrimony_tax", year: AdministrativeDeadline::ALWAYS, status: "not_applicable")
    assert_nil item(calendar, "patrimony_tax")
    assert_nil item(calendar(@semisto, 2027), "patrimony_tax")
    assert_equal [ "patrimony_tax" ], calendar.excluded_keys
    assert item(calendar(@yggdrasil), "patrimony_tax"), "l'exclusion ne vaut que pour sa structure"
  end

  test "data that says done wins over a manual not applicable" do
    AdministrativeDeadline.create!(hub: @hub, structure: @semisto, key: "vat_return", year: 2026, period: "T2", status: "not_applicable")
    assert_equal :not_applicable, item(calendar, "vat_return", "T2").state
    VatDeclaration.create!(hub: @hub, structure: @semisto, year: 2026, quarter: 2, filed_on: Date.new(2026, 7, 20))
    assert_equal :done, item(calendar, "vat_return", "T2").state
  end

  test "custom deadlines and subsidy reports join the calendar of their year" do
    AdministrativeDeadline.create!(hub: @hub, structure: @semisto, key: "custom", year: 2026, status: "todo",
                                   title: "Déposer les statuts modifiés", due_on: Date.new(2026, 11, 15))
    @hub.subsidies.create!(structure: @semisto, title: "Haies", status: "granted", granted_cents: 100_00, report_due_on: Date.new(2026, 12, 1))
    custom = calendar.items.find(&:custom?)
    assert_equal [ "Déposer les statuts modifiés", :soon ], [ custom.title, custom.state ]
    report = calendar.items.find { |i| i.key == "subsidy_report" }
    assert_match "Haies", report.title
    assert_empty calendar(@semisto, 2027).items.select(&:custom?)
  end

  test "counts and progress ignore what is not applicable" do
    cal = calendar
    assert_equal cal.items.count(&:open?), cal.counts[:open]
    assert_equal 0, cal.progress if cal.counts[:done].zero?
    assert_equal cal.items.count(&:not_applicable?), cal.counts[:not_applicable]
  end

  test "the stored row refuses unknown keys, todo outside custom, and done for every year" do
    refute AdministrativeDeadline.new(hub: @hub, structure: @semisto, key: "nope", year: 2026).valid?
    refute AdministrativeDeadline.new(hub: @hub, structure: @semisto, key: "client_listing", year: 2026, status: "todo").valid?
    refute AdministrativeDeadline.new(hub: @hub, structure: @semisto, key: "client_listing", year: 0, status: "done").valid?
    refute AdministrativeDeadline.new(hub: @hub, structure: @semisto, key: "custom", year: 2026, status: "todo").valid?
    other = structures(:catalunya_default)
    refute AdministrativeDeadline.new(hub: @hub, structure: other, key: "client_listing", year: 2026).valid?
  end
end
