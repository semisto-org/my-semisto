# v2: the « Budget » tab of an Academy session
# (`GET /api/v1/my/academy/sessions/:id/budget`), read from
# `Academio::SessionBudget`. The figures come from the service, for today's
# participants and for the target; the screen only switches between the two.
class AcademySessionBudgetResource
  class << self
    def call(page, budget, user:, hub:, writable:)
      activity = budget.activity
      { academy_session_budget: {
        id: page.list.id,
        project_id: activity.id,
        entete: {
          session: AcademySessionResource.session(page),
          onglets: AcademySessionResource.onglets(page, false),
          reglages: "/app/academy/sessions/#{page.list.id}/settings"
        },
        writable: writable,
        scenarios: budget.scenarios.map { |s| scenario(s) },
        default_scenario: budget.default_scenario.key,
        real_expenses_count: budget.real_expenses_count,
        unit_price_incl_vat_cents: budget.unit_price_incl_vat_cents,
        break_even_count: budget.break_even_count,
        categories: FinanceCategory.labels_for(hub, "expense"),
        search_suppliers: user.granted?("administratio", hub: hub),
        price_url: ("/app/academy/sessions/#{page.list.id}/pricing" if writable)
      } }
    end

    def line(line)
      { id: line.id, label: line.label, per: line.per, quantity: line.quantity.to_d.to_s("F").sub(/\.0\z/, ""), unit_cents: line.unit_cents,
        category: line.category, supplier: line.supplier, supplier_contact_id: line.supplier_contact_id, due_on: line.due_on&.iso8601 }
    end

    private

    def scenario(s)
      { key: s.key, count: s.count, revenue_cents: s.revenue_cents, revenue_detail: s.revenue_detail,
        planned_cents: s.planned_cents, real_cents: s.real_cents, remaining_cents: s.remaining_cents,
        final_cents: s.final_cents, result_cents: s.result_cents, rows: s.rows.map { |r| row(r) } }
    end

    def row(r)
      { key: "#{r.kind}-#{r.id}", kind: r.kind, label: r.label, detail: r.detail, planned_cents: r.planned_cents, real_cents: r.real_cents,
        remaining_cents: r.remaining_cents, state: r.state, due_on: r.due_on&.iso8601, line: (line(r.line) if r.line) }
    end
  end
end
