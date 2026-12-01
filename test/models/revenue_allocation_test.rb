require "test_helper"

# Administratio — ventilation d'une RECETTE sur un ou plusieurs projets (montants
# HT), pendant exact d'ExpenseAllocation. Demande Michael 2026-09-28 : une
# facture de design devait se rattacher à son projet.
class RevenueAllocationTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @design = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    @academy = Project.create!(hub: @hub, name: "Cursus 2026", kind: "academy", creator: @user)
    @revenue = @hub.revenues.create!(name: "Facture design", amount_excl_vat_euros: "1000", vat_rate: "21",
                                     status: "draft", date: Date.current)
  end

  test "une recette se ventile sur plusieurs projets, de n'importe quel kind" do
    @revenue.update!(allocations_attributes: [
      { project_id: @design.id, amount_euros: "700" },
      { project_id: @academy.id, amount_euros: "300", note: "atelier" }
    ])
    assert_equal 2, @revenue.allocations.count
    assert_equal 70_000, @revenue.allocations.find_by(project: @design).amount_cents
    assert_equal "atelier", @revenue.allocations.find_by(project: @academy).note
    assert_equal @design.id, @revenue.reload.project_id # miroir = 1re ventilation
  end

  test "la somme des ventilations ne peut pas dépasser le HT" do
    @revenue.assign_attributes(allocations_attributes: [
      { project_id: @design.id, amount_euros: "800" }, { project_id: @academy.id, amount_euros: "300" }
    ])
    assert_not @revenue.valid?
    assert_match(/dépasse le montant HT de la recette/, @revenue.errors.full_messages.join)
  end

  test "project_id posé sans ventilation (devis accepté, importeur) crée la ventilation à 100 %" do
    r = @hub.revenues.create!(name: "Acompte", amount_excl_vat_euros: "500", vat_rate: "21", project_id: @design.id)
    assert_equal [ [ @design.id, 50_000 ] ], r.allocations.pluck(:project_id, :amount_cents)
  end

  test "retirer toutes les ventilations vide le miroir" do
    @revenue.update!(allocations_attributes: [ { project_id: @design.id, amount_euros: "1000" } ])
    @revenue.update!(allocations_attributes: [ { id: @revenue.allocations.first.id, _destroy: "1" } ])
    assert_equal 0, @revenue.reload.allocations.count
    assert_nil @revenue.project_id
  end

  test "pas de ventilation vers un projet d'un autre hub" do
    foreign = Project.create!(hub: hubs(:catalunya), name: "Autre hub", kind: "circle", creator: @user)
    assert_not @revenue.allocations.new(project: foreign, amount_cents: 100).valid?
  end

  test "la part TTC suit le prorata du HT affecté" do
    @revenue.update!(allocations_attributes: [ { project_id: @design.id, amount_euros: "400" } ])
    assert_equal 48_400, @revenue.allocations.first.amount_incl_vat_cents # 1210 € × 40 %
  end

  test "les bilans lisent la ventilation : projet, rapport par projet, Academio" do
    @revenue.update!(allocations_attributes: [
      { project_id: @design.id, amount_euros: "700" }, { project_id: @academy.id, amount_euros: "300" }
    ])
    assert_equal 70_000, Reports::ProjectFinances.totals(@design)[:revenues_cents]
    lines = Reports::FinanceQuery.new(hub: @hub, from: Date.current.beginning_of_year, to: Date.current.end_of_year).by_project
    assert_equal 30_000, lines.find { _1.label == "Cursus 2026" }.revenues_cents

    report = Academio::ActivityFinancialReport.for(@academy)
    assert_equal 36_300, report.other_revenue_cents # 30 % du TTC de 1210 €
    assert_equal [ @revenue ], report.revenue_rows.map(&:revenue)
  end

  test "un projet porteur d'une ventilation ne se supprime pas en silence" do
    @revenue.update!(allocations_attributes: [ { project_id: @design.id, amount_euros: "1000" } ])
    assert_not @design.purgeable?
  end

  test "rattacher un projet design à une recette déjà facturée offre l'adhésion à ses titulaires" do
    @revenue.update!(status: "confirmed")
    granted = []
    stub_singleton(DesignClientMembership, :grant_from_revenue!, ->(rev, **) { granted << rev.id; [] }) do
      @revenue.update!(allocations_attributes: [ { project_id: @design.id, amount_euros: "1000" } ])
    end
    assert_equal [ @revenue.id ], granted
    assert DesignClientMembership.eligible?(@revenue.reload)
  end

  test "une recette ventilée sur un projet design, pas en premier, reste éligible" do
    @revenue.update!(status: "confirmed", allocations_attributes: [
      { project_id: @academy.id, amount_euros: "500" }, { project_id: @design.id, amount_euros: "500" }
    ])
    assert_equal @academy.id, @revenue.reload.project_id
    assert DesignClientMembership.eligible?(@revenue)
    assert_equal [ @design ], DesignClientMembership.design_projects(@revenue)
  end
end
