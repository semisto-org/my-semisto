# Administratio × Stripe — le 1er du mois, agrège les frais Stripe du mois écoulé via
# l'API (balance transactions) et écrit la dépense mensuelle « Stripe processing fees »
# rapprochée de sa transaction sur le compte de trésorerie Stripe (StripeLedger).
# Idempotent : StripeLedger tague `[stripe-fees:YYYY-MM]` — un re-lancement est un no-op.
class StripeMonthlyFeesJob < ApplicationJob
  queue_as :default

  def perform(month = Date.current.prev_month.strftime("%Y-%m"))
    return unless Stripe.configured?

    from = Time.parse("#{month}-01 00:00:00 UTC")
    to = from.end_of_month
    total_fees = 0
    Stripe::BalanceTransaction.list(created: { gte: from.to_i, lte: to.to_i }, limit: 100)
                              .auto_paging_each { |bt| total_fees += bt.fee.to_i }
    StripeLedger.record_monthly_fees!(month, total_fees)
  end
end
