# v2 (F7) : « Nos kilomètres » (`/app/finances/mileage`), jumeau de l'écran v1
# `financio/mileage` (ISC-1537 → ISC-1541) : les quatre chiffres, les km par
# mois et par pôle (la géométrie des barres calculée ici, comme la vue v1), les
# missions qui nous font rouler (15), qui prend sa voiture, et les jours où
# plusieurs voitures sont allées sur la même mission (8). Les km n'ont pas de
# structure : ils appartiennent aux missions du hub.
module Financio
  class MileagePage < Screen
    K = "financio.mileage.show".freeze
    BAR_PX = 150
    MISSIONS = 15
    SHARED_DAYS = 8

    def initialize(period: nil, **options)
      super(**options)
      @ledger = Financio::Ledger.new(scope, period: period)
      @mileage = Financio::Mileage.new(scope, range: @ledger.range)
    end

    def as_json(*)
      json = { frame: frame_json, title: t("#{K}.title"), subtitle: t("#{K}.subtitle"), periods: periods_json(@ledger.period),
               empty: (t("#{K}.empty") if @mileage.trips.zero?) }
      return json if @mileage.trips.zero?

      json.merge(kpis: kpis_json, months: months_json, missions: missions_json, drivers: drivers_json, shared: shared_json,
                 coverage: coverage_json)
    end

    private

    def km(value) = t("#{K}.km", km: number_with_delimiter(value.round, delimiter: " "))
    def rate = number_to_currency(@mileage.rate_cents / 100.0, unit: "€", separator: ",", format: "%n %u")

    def kpis_json
      m = @mileage
      [ { key: "km", label: t("#{K}.kpi.km"), value: km(m.total_km), tone: nil, calculation: nil,
          sub: t("#{K}.kpi.km_sub", count: m.trips, average: number_with_delimiter((m.total_km.to_f / m.trips).round, delimiter: " ")) },
        { key: "cost", label: t("#{K}.kpi.cost"), value: eur(m.cost_cents), tone: "minus", calculation: calculation_json(calculations.km_cost_calculation(m)),
          sub: t("#{K}.kpi.cost_sub", rate: rate) },
        { key: "co2", label: t("#{K}.kpi.co2"), value: t("#{K}.co2", kg: number_with_delimiter(m.co2_kg, delimiter: " ")), tone: nil, calculation: nil,
          sub: t("#{K}.kpi.co2_sub", grams: Financio::Mileage::CO2_GRAMS_PER_KM) },
        { key: "shared", label: t("#{K}.kpi.shared"), value: km(m.avoidable_km), tone: "plus", calculation: nil,
          sub: t("#{K}.kpi.shared_sub", count: m.shared_days.size) } ]
    end

    def pole_label(pole) = pole ? pole.label : t("#{K}.months.no_pole")
    def pole_color(pole) = pole ? financio_pole_hex(pole) : nil

    def months_json
      months = @mileage.months
      poles = @mileage.poles_in_use
      max = [ months.map(&:km).max, 1 ].max
      { title: t("#{K}.months.title"), hint: t("#{K}.months.hint"),
        legend: poles.map { { label: pole_label(_1), color: pole_color(_1) } },
        items: months.map do |m|
          { month: financio_month(m.month), label: financio_month(m.month, format: :long), km: m.km.positive? ? km(m.km) : nil,
            per_hour: (t("#{K}.months.per_hour", value: financio_decimal(m.km_per_hour)) if m.km_per_hour && m.km.positive?),
            parts: poles.reverse.filter_map do |pole|
              value = m.km_by_pole[pole].to_i
              { label: pole_label(pole), color: pole_color(pole), km: km(value), height: financio_bar_height(value, max, BAR_PX) } if value.positive?
            end }
        end }
    end

    def missions_json
      missions = @mileage.missions.first(MISSIONS)
      cap = [ missions.filter_map(&:km_per_hour).max.to_f, 1 ].max
      { title: t("#{K}.missions.title"),
        columns: %w[mission pole km trips per_trip hours per_hour].index_with { t("#{K}.missions.#{_1}") },
        no_hours: t("#{K}.missions.no_hours"),
        rows: missions.map do |mission|
          kph = mission.km_per_hour
          { name: mission.project&.name || "–", pole: mission.project&.pole&.label || t("#{K}.months.no_pole"),
            km: number_with_delimiter(mission.km, delimiter: " "), trips: mission.trips.to_s,
            per_trip: km(mission.km_per_trip.to_f), hours: financio_hours(mission.hours),
            per_hour: (financio_decimal(kph) if kph), per_hour_bar: (kph ? (kph / cap * 100).round(1) : nil) }
        end }
    end

    def drivers_json
      drivers = @mileage.drivers
      top = [ drivers.map(&:km).max.to_i, 1 ].max
      { title: t("#{K}.drivers.title"), rate: t("#{K}.drivers.rate", rate: rate), hint: t("#{K}.drivers.hint"),
        items: drivers.map do |driver|
          { name: driver.user&.full_name || "–", trips: t("#{K}.drivers.trips", count: driver.trips), km: km(driver.km),
            amount: eur(driver.km * @mileage.rate_cents), bar: [ driver.km * 100.0 / top, 0.5 ].max.round(1) }
        end }
    end

    def shared_json
      shared = @mileage.shared_days
      avoidable = @mileage.avoidable_km
      { title: t("#{K}.shared.title"),
        hint: if shared.any?
                t("#{K}.shared.hint", count: shared.size, km: number_with_delimiter(avoidable, delimiter: " "),
                                      amount: eur(avoidable * @mileage.rate_cents), kg: (avoidable * Financio::Mileage::CO2_GRAMS_PER_KM / 1000.0).round)
              else
                t("#{K}.shared.none")
              end,
        columns: { day: t("#{K}.shared.day"), mission: t("#{K}.shared.mission"), avoidable: t("#{K}.shared.avoidable") },
        items: shared.first(SHARED_DAYS).map do |day|
          { day: l(day.day, format: :short), mission: day.project&.name || "–", cars: t("#{K}.shared.cars_count", count: day.cars),
            avoidable: km(day.avoidable_km) }
        end }
    end

    def coverage_json
      without = @mileage.without_pole_km
      ratio = without.to_f / @mileage.total_km
      t("financio.coverage.km_without_pole", percent: financio_percent(ratio)) if without.positive? && ratio >= 0.01
    end
  end
end
