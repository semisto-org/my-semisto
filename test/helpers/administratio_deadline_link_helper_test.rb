require "test_helper"

# v2 (A21) : une échéance liée à un exercice ouvre sa fiche dans l'écran React ;
# les autres liens restent ceux de la v1.
class AdministratioDeadlineLinkHelperTest < ActionView::TestCase
  include AdministratioHelper

  test "un exercice ouvre sa fiche v2, le reste garde sa route" do
    hub = hubs(:wallonie)
    structure = Structure.default_for(hub)
    fy = hub.fiscal_years.create!(structure: structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    assert_equal "/app/administration/fiscal-years?record=#{fy.id}&structure_id=#{structure.id}",
                 deadline_link_path([ :administratio_fiscal_year_path, fy ])
    assert_equal administratio_deadlines_path, deadline_link_path([ :administratio_deadlines_path ])
  end

  test "le budget de l'année s'ouvre dans l'écran v2 du Budget" do
    assert_equal "/app/administration/budget?structure_id=4&year=2027",
                 deadline_link_path([ :administratio_budget_path, { structure_id: 4, year: 2027 } ])
  end

  test "la gouvernance d'une structure s'ouvre dans l'écran v2 de la Gouvernance" do
    assert_equal "/app/administration/governance?structure_id=4",
                 deadline_link_path([ :administratio_governance_path, { structure_id: 4 } ])
  end

  test "un subside ouvre sa fiche dans l'écran v2 des Subsides" do
    hub = hubs(:wallonie)
    structure = structures(:semisto_asbl)
    funder = hub.contacts.create!(kind: "organisation", organisation_name: "Région wallonne (essai)")
    subsidy = hub.subsidies.create!(structure: structure, funder: funder, title: "Biodiversité (essai)", status: "granted",
                                    granted_cents: 1_000_00, report_due_on: Date.new(2027, 3, 31))
    assert_equal "/app/administration/subsidies?record=#{subsidy.id}&structure_id=#{structure.id}",
                 deadline_link_path([ :administratio_subsidy_path, subsidy ])
  end
end
