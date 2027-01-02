module Reports
  # ISC-39 (art. 1161 #10) — Timesheets « par personne, projet et plage de dates ».
  # L'écran Rapports n'avait qu'un total par projet ; les trois axes de l'article
  # manquaient, et c'est justement leur croisement qui sert (qui a passé combien
  # de temps sur quoi).
  #
  # ISC-39b ajoute l'axe **facturable / bénévole** : dans une association qui vit
  # de prestations ET de bénévolat, un total d'heures indifférencié ne dit rien.
  #
  # Un Timesheet est un recordable : il passe donc par `Recording.visible_to`
  # comme le reste (art. 1161 §10.2), et son projet est le bucket du recording.
  class TimesheetQuery
    # ISC-1239 (#1242) — la ligne gagne `beyond_package_hours` À CÔTÉ de
    # `billable_hours`, jamais à sa place : le hors-forfait est une COUPE des
    # heures facturables (`billable_hours = within_package_hours +
    # beyond_package_hours`), ce qui garde le ratio facturable/Semos exactement
    # tel qu'il était défini.
    #
    # `subject` porte l'objet regroupé lui-même (la personne ou le projet) : « Mes
    # heures » en tire le lien vers le Reporting du projet, sans refaire un
    # aller-retour par le libellé.
    Row = Struct.new(:subject, :label, :hours, :billable_hours, :within_package_hours, :beyond_package_hours,
                     :volunteer_hours, keyword_init: true)

    # #747 — la VALORISATION des heures facturables : heures × `rate_cents`, et
    # seulement pour les entrées qui portent un taux. Une entrée facturable sans
    # taux compte dans les heures et pas dans l'euro — c'est ce qui permet de
    # dire « 62 % facturé » même quand personne n'a saisi de tarif.
    # `tracked_only:` — appliquer ou non la règle #112 (les projets dont le suivi
    # du temps est DÉSACTIVÉ ne comptent pas).
    #
    # Elle n'est PAS le défaut, et c'est délibéré. `time_tracking_enabled` vaut
    # `false` à la création d'un projet : l'activer partout d'un coup viderait
    # l'écran Reporting de la plupart des hubs, ce qui est un changement de
    # produit et pas un détail d'implémentation. « Mes heures » et le profil
    # l'appliquent — ils le faisaient déjà, chacun chez soi — le Reporting non,
    # comme avant. L'écart est donc EXPLICITE ici plutôt que caché dans deux
    # contrôleurs qui ne se parlent pas ; à trancher avec Michael.
    def initialize(user:, hub:, from:, to:, person: nil, project: nil, tracked_only: false)
      @user = user
      @hub = hub
      @from = from
      @to = to
      @person = person
      @project = project
      @tracked_only = tracked_only
    end

    # Les entrées retenues, déjà filtrées et prêtes à être agrégées sur n'importe
    # quel axe. `entry` porte le Timesheet, son projet, son auteur et son recording.
    def entries
      @entries ||= begin
        # #893 — `outside_demo` : même règle que le total du hub. Les trois axes de
        # cet écran (personne, projet, facturable) servent à facturer et à
        # rembourser ; des heures de démonstration y seraient une erreur
        # comptable, pas un détail d'affichage.
        scope = Recording.visible_to(@user, @hub).active.outside_demo
                         .where(recordable_type: "Timesheet")
                         .preload(:bucket, recordable: :user)
        scope = scope.where(bucket_id: @project.id) if @project

        scope.filter_map do |recording|
          sheet = recording.recordable
          next if sheet.nil?
          next unless sheet.worked_on&.between?(@from, @to)
          next if @person && sheet.user_id != @person.id
          # #112 — le suivi du temps désactivé retire les entrées du projet. La
          # règle vivait dans `MyTimesheetsController` ; elle est ici désormais,
          # écrite une fois, et le caller dit s'il l'applique (cf. `tracked_only`).
          next if @tracked_only && !recording.bucket&.time_tracking_enabled?

          { sheet: sheet, project: recording.bucket, user: sheet.user, recording: recording }
        end
      end
    end

    def total_hours = sum(entries)
    def billable_hours = sum(entries.select { |e| e[:sheet].billable? })
    def volunteer_hours = sum(entries.reject { |e| e[:sheet].billable? })

    # #1242 — les TROIS totaux de l'écran. `billable_hours` ne bouge pas de
    # définition : il reste TOUT ce qui est facturable, hors forfait compris —
    # sans quoi le ratio « part facturée » changerait de sens sans prévenir, et
    # les heures qui dépassent le forfait passeraient pour du bénévolat.
    def within_package_hours = sum(entries.select { |e| e[:sheet].billable? && !e[:sheet].beyond_package? })
    def beyond_package_hours = sum(entries.select { |e| e[:sheet].beyond_package? })

    # #747 — la part FACTURÉE, en pourcentage entier. `nil` quand il n'y a aucune
    # heure : « 0 % facturé » sur une période vide serait faux (rien n'a été ni
    # facturé ni donné), et un `0/0` lèverait. C'est la vue qui décide quoi dire
    # de ce `nil` — ici on ne ment pas pour éviter une branche.
    def billable_share
      return nil if total_hours.zero?

      ((billable_hours / total_hours) * 100).round
    end

    # La valorisation des heures facturables, en CENTIMES — l'unité de
    # `rate_cents`, gardée jusqu'à l'affichage pour ne pas arrondir deux fois.
    # Seules les entrées qui portent un taux comptent : sans taux, on ne sait pas
    # ce que l'heure vaut, et l'inventer serait pire que se taire.
    def billable_value_cents
      valued_entries.sum { |e| (e[:sheet].hours.to_f * e[:sheet].rate_cents.to_i).round }
    end

    # Y a-t-il seulement un taux quelque part ? La ligne € ne se rend pas sinon —
    # « 0 € » sur des heures facturables non tarifées dirait que le travail ne
    # vaut rien, alors qu'il n'est simplement pas chiffré.
    def valued? = valued_entries.any?

    # Les heures effectivement TARIFÉES, pour que la vue puisse dire sur quelle
    # assiette porte l'euro affiché quand elle diffère du total facturable.
    def valued_hours = sum(valued_entries)

    def by_person = group_rows { |e| e[:user] }.sort_by { |row| -row.hours }
    def by_project = group_rows { |e| e[:project] }.sort_by { |row| -row.hours }

    def people = @hub.users.where(kind: "human").by_name.order(:email_address)
    def projects = @hub.projects.active.order(:name)

    private

    def valued_entries
      @valued_entries ||= entries.select { |e| e[:sheet].billable? && e[:sheet].rate_cents.to_i.positive? }
    end

    def sum(list) = list.sum { |e| e[:sheet].hours.to_f }.round(2)

    def group_rows
      entries.group_by { |e| yield(e) }.filter_map do |key, list|
        next if key.nil?
        Row.new(
          subject: key,
          label: key.respond_to?(:display_name) ? key.display_name : HoursTargets.label(key),
          hours: sum(list),
          billable_hours: sum(list.select { |e| e[:sheet].billable? }),
          within_package_hours: sum(list.select { |e| e[:sheet].billable? && !e[:sheet].beyond_package? }),
          beyond_package_hours: sum(list.select { |e| e[:sheet].beyond_package? }),
          volunteer_hours: sum(list.reject { |e| e[:sheet].billable? })
        )
      end
    end
  end
end
