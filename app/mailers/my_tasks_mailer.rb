class MyTasksMailer < ApplicationMailer
  # Les liens de l'email pointent le MÊME endroit que ceux de l'écran :
  # `everything_item_path` sait quel chemin profond mène à chaque type.
  helper EverythingHelper

  # Le lundi matin : ce qui m'est assigné et reste ouvert, hub par hub.
  #
  # Un utilisateur appartient à plusieurs hubs ; envoyer un email par hub
  # ferait trois emails le même matin. Un seul, groupé, dit la même chose.
  #
  # Rien à faire ⇒ pas d'email. Un message hebdomadaire qui annonce zéro tâche
  # apprend à ignorer les suivants. (#886 : cette règle N'A PAS BOUGÉ — « qui
  # reçoit quoi et quand » est hors périmètre de la passe d'apparence.)
  #
  # ── #886 — L'E-MAIL RACONTE LA MÊME HISTOIRE QUE L'ÉCRAN ────────────────────
  # Michael, 2026-08-24 : « pour aider l'utilisateur à avancer dans ses tâches ».
  # Une liste brute n'aide pas. Ce qui aide, c'est la distinction que l'écran
  # « Mes tâches » fait déjà : ce qui est EN RETARD, ce que j'ai marqué
  # PRIORITAIRE, et ce qui ARRIVE. On la calcule ici plutôt que dans la vue —
  # une vue qui trie est une vue qui finira par trier autrement que l'écran.
  def weekly(user)
    @user = user
    @par_hub = user.hubs.order(:name).filter_map do |hub|
      recordings = MyTasksQuery.new(user, hub).open_recordings
      [ hub, sections_pour(user, hub, recordings) ] if recordings.any?
    end
    return if @par_hub.empty?

    @total = @par_hub.sum { |_, sections| sections[:total] }
    @en_retard = @par_hub.sum { |_, sections| sections[:en_retard].size }
    # Boucle « emails utiles » (2026-09-27) — CE QUE L'EMAIL ANNONCE, C'EST LA
    # SEMAINE. « Tes 92 tâches de la semaine » était faux : la plupart n'avaient
    # ni échéance ni priorité, et l'email les listait toutes (68 lignes pour
    # Michael). Le compte qui fait foi est celui des trois piles qui demandent
    # quelque chose cette semaine — en retard, prioritaires, à rendre d'ici
    # dimanche ; le reste n'est plus qu'un nombre et un lien vers « Mes tâches ».
    @a_faire = @par_hub.sum { |_, sections| sections[:a_faire] }
    @autres = @total - @a_faire

    mail(to: user.email_address, subject: sujet)
  end

  private

  # Trois piles, dans l'ordre où on veut les lire — et une tâche n'apparaît
  # qu'UNE fois : en retard prime sur prioritaire, qui prime sur le reste. Sans
  # cette exclusion, une tâche en retard ET prioritaire serait comptée deux fois,
  # et l'e-mail annoncerait plus de travail qu'il n'y en a.
  def sections_pour(user, hub, recordings)
    prioritaires_ids = UpNextItem.recordings_for(user, hub).map(&:id).to_set

    en_retard = recordings.select { |r| en_retard?(r) }
    reste = recordings - en_retard
    prioritaires = reste.select { |r| prioritaires_ids.include?(r.id) }
    reste -= prioritaires
    cette_semaine = reste.select { |r| cette_semaine?(r) }

    { en_retard: trier(en_retard), prioritaires: trier(prioritaires), cette_semaine: trier(cette_semaine),
      a_faire: en_retard.size + prioritaires.size + cette_semaine.size, total: recordings.size }
  end

  # Le sujet dit la semaine, pas l'inventaire : « 3 tâches pour ta semaine, dont
  # 2 en retard ». Sans rien d'urgent, il le dit aussi — l'email part quand même
  # (qui reçoit quoi et quand n'a pas bougé), mais il ne prétend plus rien.
  def sujet
    return t("mailers.weekly_tasks.subject_calme") if @a_faire.zero?

    base = t("mailers.weekly_tasks.subject_semaine", count: @a_faire)
    @en_retard.positive? ? t("mailers.weekly_tasks.subject_retard", base: base, count: @en_retard) : base
  end

  # « en retard depuis le 1 nov. » se lisait comme une date À VENIR : c'était
  # le 1er novembre 2025. Hors de l'année en cours, l'année s'écrit.
  helper_method def date_echeance(date)
    date.year == Date.current.year ? I18n.l(date, format: :short) : I18n.l(date, format: :long)
  end

  # D'ici dimanche soir, aujourd'hui compris — la semaine du lundi où l'email part.
  def cette_semaine?(recording)
    echeance = recording.recordable.try(:due_on)
    echeance.present? && echeance.between?(Date.current, Date.current.end_of_week)
  end

  def en_retard?(recording)
    echeance = recording.recordable.try(:due_on)
    echeance.present? && echeance < Date.current
  end

  # Ce qui presse en tête, le sans-date à la fin — l'ordre de l'écran.
  def trier(recordings)
    recordings.sort_by { |r| [ r.recordable.try(:due_on) ? 0 : 1, r.recordable.try(:due_on) || Date.current ] }
  end
end
