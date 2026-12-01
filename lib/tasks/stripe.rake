# Backfill compta du compte Stripe LIVE (nouveau compte, données API depuis 2026-03).
# Rejoue l'historique des balance transactions à travers StripeLedger — idempotent
# (tags [stripe-*] dans les memos). Non destructif : les anciennes saisies manuelles
# nettes qui font doublon sont LISTÉES, jamais supprimées.
#
#   bin/rails stripe:backfill
namespace :stripe do
  desc "Backfill des transactions Stripe (paiements, payouts, remboursements, frais) via l'API"
  task backfill: :environment do
    abort("Stripe n'est pas configuré (STRIPE_SECRET_KEY)") unless Stripe.configured?

    stats = Hash.new(0)
    months = Hash.new(0)
    Stripe::BalanceTransaction.list(limit: 100).auto_paging_each do |bt|
      date = Time.at(bt.created).to_date
      months[date.strftime("%Y-%m")] += bt.fee.to_i
      case bt.type
      when "payment", "charge"
        # Retrouve le Payment par le payment intent de la charge source.
        charge = Stripe::Charge.retrieve(bt.source)
        payment = Payment.find_by(stripe_payment_intent_id: charge.payment_intent)
        if payment
          StripeLedger.record_payment!(payment) && stats[:paiements] += 1
        else
          # Paiement hors flux Terranova (lien direct, topup…) → transaction brute seule,
          # avec recette générique, via le même chemin idempotent.
          hub = StripeLedger.default_hub
          tag = "[stripe-payment:#{bt.id}]"
          unless StripeLedger.tagged?(hub, tag)
            tx = StripeLedger.account_for(hub).transactions.create!(
              date: date, amount_cents: bt.amount, counterpart: "Stripe",
              memo: "#{bt.description.presence || 'Paiement Stripe'} #{tag}",
              status: "unmatched", source: "manual"
            )
            revenue = Revenue.create!(
              hub_id: hub.id, name: bt.description.presence || "Paiement Stripe",
              category: "Formations", amount_excl_vat_cents: bt.amount,
              vat_rate: "exempt", payment_method: "bank_card",
              status: "received", date: date, received_at: date
            )
            tx.reconcile_with!(revenue)
            stats[:paiements_hors_flux] += 1
          end
        end
      when "payout"
        # Le montant SIGNÉ : un payout « inverse » (Stripe prélève Triodos pour
        # renflouer un solde négatif) est positif.
        StripeLedger.record_payout!(payout_id: bt.source, balance_cents: bt.amount, date: date) && stats[:payouts] += 1
      when "topup"
        StripeLedger.record_topup!(topup_id: bt.source, amount_cents: bt.amount, date: date, description: bt.description) && stats[:recharges] += 1
      when "refund", "payment_refund"
        StripeLedger.record_refund!(charge_id: bt.source, amount_cents: bt.amount.abs, date: date, description: bt.description) && stats[:remboursements] += 1
      else
        stats["ignores_#{bt.type}".to_sym] += 1
      end
    end

    # Frais par mois — mois courant exclu (le job mensuel le prendra une fois clos).
    months.each do |month, fees|
      next if month == Date.current.strftime("%Y-%m")
      StripeLedger.record_monthly_fees!(month, fees) && stats[:mois_de_frais] += 1
    end

    stats.each { |k, v| puts "#{k}=#{v}" }

    # Doublons probables : saisies manuelles nettes antérieures au backfill.
    account = StripeLedger.account_for(StripeLedger.default_hub)
    legacy = account.transactions.where.not("memo LIKE '%[stripe-%'").where.not("memo LIKE '%[stripe:%'")
    if legacy.any?
      puts "\nSaisies manuelles préexistantes à vérifier (doublons probables — suppression à la main) :"
      legacy.order(:date).each { |t| puts "  tx##{t.id} #{t.date} #{t.amount_cents / 100.0} #{t.memo.to_s[0, 60]} [#{t.status}]" }
    end
    puts "solde compte Stripe=#{account.balance_cents / 100.0}"
  end
end
