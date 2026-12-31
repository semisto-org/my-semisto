module Reports
  # ISC-884 (#1033) — LE POINTAGE D'UNE JOURNÉE : qui a travaillé, combien
  # d'heures chacun, et le total du jour.
  #
  # Pourquoi PAS `Reports::TimesheetQuery`, alors qu'elle lit la même matière.
  # Celle-là MATÉRIALISE chaque entrée (`filter_map` sur les recordings, puis des
  # sommes en Ruby) parce qu'elle sert cinq axes à la fois — personne, projet,
  # facturable, kilomètres, valorisation. Le fil d'activité, lui, n'a besoin que
  # d'une somme groupée par (jour, personne) sur une plage de dates ; charger
  # tout l'historique de pointage d'un hub pour dessiner un encart serait
  # exactement ce que le critère interdit (« l'agrégation se fait en base, pas en
  # Ruby ligne à ligne »). Deux besoins, deux formes ; la RÈGLE D'ACCÈS, elle,
  # n'est PAS recopiée — les deux passent par `Recording.visible_to`.
  #
  # LA DATE RETENUE EST `worked_on`, LE JOUR TRAVAILLÉ — pas `created_at`, le
  # jour de saisie. Michael a écrit « timesheets créés » et « enregistrés à une
  # date », ce qui pointe littéralement la saisie ; mais un fil qui annoncerait
  # « le 2 septembre, quelqu'un a saisi des heures du 28 août » raconterait un
  # geste administratif, pas du travail, et le total du jour ne voudrait plus
  # rien dire. Arbitrage rendu, renversable d'un mot : c'est la colonne nommée
  # ici et nulle part ailleurs.
  #
  # `worked_on` est une DATE en base, pas un horodatage : la comparaison ne
  # traverse aucun fuseau. C'est ce qui met cette requête hors d'atteinte du
  # piège UTC du dépôt (la production tourne en UTC ; toute comparaison de dates
  # sur un `created_at` passerait par `in_time_zone`).
  class TimesheetDaySummary
    # Une personne et ses heures sur une journée.
    Row = Struct.new(:user, :hours, keyword_init: true)
    # Une journée : ses lignes (décroissant par heures) et son total.
    DayView = Struct.new(:date, :lignes, :total, keyword_init: true)

    # `from` / `to` bornent la fenêtre de la TRANCHE de fil qu'on est en train de
    # rendre ; `nil` des deux côtés veut dire « sans borne » (première tranche
    # vers le haut, dernière tranche vers le bas). C'est ce qui garantit qu'une
    # journée pointée n'apparaît ni deux fois ni jamais — voir
    # `ActivityController#slice_clockings`.
    def initialize(user:, hub:, from: nil, to: nil, person: nil, project: nil)
      @user = user
      @hub = hub
      @from = from
      @to = to
      @person = person
      @project = project
    end

    # `{ Date => Jour }` — la forme que `ActivityDays#build_days` sait unir aux
    # journées d'événements.
    def by_date
      @by_date ||= begin
        rows_by_day = Hash.new { |h, k| h[k] = [] }
        people = User.where(id: aggregate.map { |(_day, user_id, _hours)| user_id }.uniq).index_by(&:id)

        aggregate.each do |day, user_id, hours|
          person = people[user_id]
          next if person.nil?

          rows_by_day[day] << Row.new(user: person, hours: hours.to_f)
        end

        rows_by_day.transform_values! do |rows|
          rows.sort_by! { |l| [ -l.hours, l.user.display_name.to_s.downcase ] }
          rows
        end
        rows_by_day.each_with_object({}) do |(day, rows), acc|
          acc[day] = DayView.new(date: day, lignes: rows, total: rows.sum(&:hours))
        end
      end
    end

    private

    # UNE requête, groupée en base : `[[worked_on, user_id, SUM(hours)], …]`.
    # `Recording.visible_to` porte l'isolation hub ET l'accès projet en SQL —
    # jamais un post-filtrage Ruby, qui laisserait passer une ligne d'ailleurs.
    def aggregate
      @aggregate ||= begin
        scope = Recording.visible_to(@user, @hub).active
                         .where(recordable_type: "Timesheet")
                         .joins("INNER JOIN timesheets ON timesheets.id = recordings.recordable_id")
        scope = scope.where(bucket_id: @project) if @project.present?
        scope = scope.where(timesheets: { user_id: @person }) if @person.present?
        scope = scope.where("timesheets.worked_on >= ?", @from) if @from
        scope = scope.where("timesheets.worked_on <= ?", @to) if @to

        scope.group("timesheets.worked_on", "timesheets.user_id")
             .pluck(Arel.sql("timesheets.worked_on"),
                    Arel.sql("timesheets.user_id"),
                    Arel.sql("SUM(timesheets.hours)"))
      end
    end
  end
end
