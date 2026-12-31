# ISC-1552 — LE PONT AVEC ADMINISTRATIF : pourquoi la Vue d'ensemble
# d'Administratif et la lentille ne montrent pas le même total, au centime.
#
# Les deux écrans lisent les MÊMES pièces. Ils ne les comptent pas pareil :
# Administratif additionne le TTC de toutes les pièces de l'année civile, quel
# que soit leur statut ; la lentille retient le HT des pièces réalisées, datées
# jusqu'à aujourd'hui. L'écart n'est donc pas une erreur, mais tant qu'il n'est
# pas CHIFFRÉ il se lit comme une. Chaque marche est calculée ici, et la
# dernière retombe exactement sur `Overview` — le test le vérifie.
module Financio
  class Reconciliation
    Bridge = Struct.new(:admin_ttc_cents, :vat_cents, :unrealized_cents, :future_cents, :lens_cents, keyword_init: true) do
      # La preuve que le pont est complet : chaque marche retombe sur l'écran.
      def closes? = admin_ttc_cents - vat_cents - unrealized_cents - future_cents == lens_cents
    end

    attr_reader :scope

    def initialize(scope)
      @scope = scope
    end

    def year = scope.today.year

    def revenues
      @revenues ||= begin
        all = scope.all_revenues
        bridge(all.where("#{Scope::REVENUE_DATE} BETWEEN ? AND ?", *calendar_year),
               all.where("#{Scope::REVENUE_DATE} > ?", scope.today),
               unrealized: ->(rel) { rel.where.not(status: Scope::REALIZED_REVENUE_STATUSES) },
               lens: Overview.new(scope).revenues_cents)
      end
    end

    def expenses
      @expenses ||= begin
        all = scope.all_expenses
        bridge(all.where("#{Scope::EXPENSE_DATE} BETWEEN ? AND ?", *calendar_year),
               all.where("#{Scope::EXPENSE_DATE} > ?", scope.today),
               unrealized: ->(rel) { rel.where(status: "planned") },
               lens: Overview.new(scope).expenses_cents)
      end
    end

    private

    # La même année civile que la Vue d'ensemble d'Administratif, et la même
    # règle de date (`COALESCE(date de pièce, création)`) — posée par l'appelant,
    # avec la constante de `Scope` écrite en toutes lettres.
    def calendar_year = [ Date.new(year, 1, 1), Date.new(year, 12, 31) ]

    def bridge(year_records, after_today, unrealized:, lens:)
      ttc = year_records.sum(:total_incl_vat_cents)
      ht = year_records.sum(:amount_excl_vat_cents)
      not_realized = unrealized.call(year_records)
      future = year_records.merge(after_today).where.not(id: not_realized.select(:id)).sum(:amount_excl_vat_cents)
      Bridge.new(admin_ttc_cents: ttc, vat_cents: ttc - ht, unrealized_cents: not_realized.sum(:amount_excl_vat_cents),
                 future_cents: future, lens_cents: lens)
    end
  end
end
