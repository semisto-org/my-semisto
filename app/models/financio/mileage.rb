# ISC-1537 → ISC-1541 — « NOS KILOMÈTRES » : combien on roule en voiture pour
# mener nos missions.
#
# LA RÈGLE DE SAISIE qui fonde tout l'écran (Michael, 2026-09-23) : seul·e la
# personne qui conduit déclare des km, parce que ce sont eux qui partent en
# note de frais ; les passager·es n'en déclarent pas. Chaque ligne avec des km
# est donc UNE VOITURE qui a roulé. On ne cherche pas à savoir qui covoiture
# avec qui — l'écran regarde combien on roule, pas qui voyage avec qui.
#
# CE QU'IL NE FAIT PAS : dire ce qui a été remboursé (le circuit des notes de
# frais reste hors de l'écran), ni fixer un objectif de km par heure (un
# repère pour en parler, pas une cible). Décisions du 2026-09-23.
module Financio
  class Mileage
    # Moyenne d'une voiture en Belgique — hypothèse affichée à l'écran, à
    # affiner si l'équipe veut chiffrer au plus juste.
    CO2_GRAMS_PER_KM = 170

    Month = Struct.new(:month, :km_by_pole, :hours, keyword_init: true) do
      def km = km_by_pole.values.sum
      def km_per_hour = hours.positive? ? km / hours : nil
    end
    Mission = Struct.new(:project, :km, :trips, :drivers, :hours, keyword_init: true) do
      def km_per_trip = trips.positive? ? km.to_f / trips : nil
      def km_per_hour = hours.positive? ? km / hours : nil
    end
    Driver = Struct.new(:user, :km, :trips, keyword_init: true)
    SharedDay = Struct.new(:project, :day, :cars, :km, :avoidable_km, keyword_init: true)

    attr_reader :scope, :range

    def initialize(scope, range: scope.year_to_date)
      @scope = scope
      @range = range
    end

    def rate_cents = scope.hub.mileage_rate_cents

    def rows
      @rows ||= scope.timesheets.where(worked_on: range).where("timesheets.kilometers > 0")
                     .pluck("recordings.bucket_id", "timesheets.user_id", "timesheets.worked_on", "timesheets.kilometers")
    end

    def total_km = rows.sum { _1[3] }
    def trips = rows.size
    def cost_cents = total_km * rate_cents
    def co2_kg = (total_km * CO2_GRAMS_PER_KM / 1000.0).round

    def projects = @projects ||= scope.hub.projects.where(id: rows.map(&:first).uniq).includes(:pole).index_by(&:id)

    # ISC-1538 — par mois, découpés par pôle, avec les heures de TOUTES les
    # missions du mois en regard (km par heure de mission déclarée).
    def months
      hours = scope.timesheets.where(worked_on: range)
                   .group(Arel.sql("date_trunc('month', timesheets.worked_on)::date")).sum(:hours)
      by_month = rows.group_by { _1[2].beginning_of_month }
      first = range.first.beginning_of_month
      count = ((range.last.year * 12 + range.last.month) - (first.year * 12 + first.month)) + 1
      (0...count).map do |i|
        month = first >> i
        km = Hash.new(0)
        by_month.fetch(month, []).each { |pid, _, _, k| km[projects[pid]&.pole] += k }
        Month.new(month: month, km_by_pole: km, hours: hours[month].to_f)
      end
    end

    def poles_in_use = months.flat_map { _1.km_by_pole.keys }.uniq.sort_by { _1 ? [ 0, _1.position ] : [ 1, 0 ] }

    def without_pole_km = rows.sum { |pid, _, _, k| projects[pid]&.pole ? 0 : k }

    # ISC-1539 — les missions qui font rouler.
    def missions
      hours = scope.timesheets(project_ids: projects.keys).where(worked_on: range).group("recordings.bucket_id").sum(:hours)
      rows.group_by(&:first).map do |pid, list|
        Mission.new(project: projects[pid], km: list.sum { _1[3] }, trips: list.size,
                    drivers: list.map { _1[1] }.uniq.size, hours: hours[pid].to_f)
      end.sort_by { -_1.km }
    end

    # ISC-1540 — qui prend sa voiture (visible par tous, décision 2026-09-23).
    def drivers
      users = scope.hub.users.where(id: rows.map { _1[1] }.uniq).index_by(&:id)
      rows.group_by { _1[1] }.map { |uid, list| Driver.new(user: users[uid], km: list.sum { _1[3] }, trips: list.size) }
          .sort_by { -_1.km }
    end

    # ISC-1541 — plusieurs voitures vers la même mission le même jour. SANS
    # AUCUN NOM : on compte les voitures, on ne dit pas à qui elles sont.
    # « Partageables » = tous les km sauf le plus long trajet du jour —
    # l'hypothèse prudente où une seule voiture aurait fait la route la plus
    # longue.
    def shared_days
      @shared_days ||= rows.group_by { [ _1[0], _1[2] ] }.filter_map do |(pid, day), list|
        per_car = list.group_by { _1[1] }.transform_values { |l| l.sum { _1[3] } }.values
        next if per_car.size < 2
        SharedDay.new(project: projects[pid], day: day, cars: per_car.size, km: per_car.sum, avoidable_km: per_car.sum - per_car.max)
      end.sort_by { -_1.avoidable_km }
    end

    def avoidable_km = shared_days.sum(&:avoidable_km)
  end
end
