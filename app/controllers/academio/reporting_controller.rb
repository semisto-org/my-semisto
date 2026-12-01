module Academio
  # Phase 6b.2 — reporting NON financier d'Academio (ISC-242 famille). Une lentille
  # d'AGRÉGATION sur les activités de formation du hub : elle NE crée aucun modèle et
  # se contente d'agréger l'existant (Project kind:academy, Participant,
  # ParticipantCategory, ScheduleEntry, Attendance).
  #
  # Grant-gated `academio` (hérite d'InterfaceController) + isolation hub stricte :
  # toutes les agrégations partent de `current_hub.projects` (les activités du hub),
  # et les recordings agrégés sont contraints à ces buckets — aucune fuite inter-hubs.
  #
  # ── Périmètre ────────────────────────────────────────────────────────────────
  # Le financier (revenus / paiements) est HORS PÉRIMÈTRE : il dépend des « packs »
  # (arbitrage produit ouvert) et n'est donc PAS calculé ici. Le reporting projet
  # financier vit ailleurs (`ReportingController#show`, par projet).
  #
  # ── Formules (documentées, cf. la PR) ────────────────────────────────────────
  #   inscrits (par activité)  = nb de Participant (statut registered|confirmed) —
  #                              exclut cancelled ET waitlist, qui n'occupent pas de place.
  #   quota (par activité)     = Σ ParticipantCategory.quota (les catégories sans quota → 0).
  #   remplissage              = inscrits / quota  (nil si quota == 0 : « — »).
  #   sessions (par activité)  = nb de ScheduleEntry datés (starts_at renseigné) —
  #                              même définition que la matrice de présences.
  #   présences (par activité) = nb d'Attendance présentes (present=true) reliant un
  #                              participant INSCRIT à une session datée de CETTE activité.
  #   séances ÉVALUABLES       = séances passées OU déjà pointées (jamais les séances à venir).
  #   taux de présence         = présences / (inscrits × séances évaluables)  (nil si 0 ⇒ « — »).
  #
  #   Totaux hub (agrégats GLOBAUX, pondérés — pas une moyenne naïve par activité) :
  #     remplissage moyen = Σ inscrits / Σ quota
  #     présence moyenne  = Σ présences / Σ (inscrits × séances évaluables)
  #
  #   La capacité (quota) suit AcademioHelper#academy_capacity : les PLACES déclarées sur
  #   l'activité priment, la somme des quotas de catégories ne sert que de repli.
  class ReportingController < InterfaceController
    self.interface_key = "academio"

    ENROLLED_STATUSES = %w[registered confirmed].freeze

    def show
      @activities = hub_academy_projects
                      .includes(:training_type, :training_location,
                                tools: :root_recording) # ISC-840 — la ligne mène à l'outil « Formation »
                      .order(:name)
                      .to_a
      ids = @activities.map(&:id)

      # #1077 — « inscrits » compte désormais les PLACES PRISES : une inscription
      # abandonnée sur la page Stripe n'en a jamais pris. Le remplissage se calculait
      # sur des places que personne n'avait payées, et une formation s'annonçait
      # pleine à tort. Les inscriptions en attente d'acompte gardent leur colonne.
      seats      = Academio::SeatCounts.by_activity(ids)
      quota      = quota_by_activity(ids)
      sessions   = sessions_by_activity(ids)
      evaluated  = evaluated_sessions_by_activity(ids)
      present    = present_by_activity(ids)
      seances    = seance_span_by_activity(ids)
      # Refonte, étape 6 (2026-10-17) — la recette ATTENDUE a quitté le Remplissage :
      # tout l'argent d'Academy (encaissé, attendu, en retard) vit dans Argent. Ce
      # tableau répond à une seule question : « est-ce que ça se remplit ? ».

      @rows = @activities.map do |activity|
        counts = seats[activity.id]
        i = counts.taken
        # Capacité = définition unique (AcademioHelper#academy_capacity) : les PLACES
        # déclarées sur l'activité priment, la somme des quotas de catégories ne sert que
        # de repli. Avant, seule la somme des quotas comptait : une activité avec 18 places
        # affichait « — » et son remplissage était incalculable.
        q = helpers.academy_capacity(activity, quota[activity.id]).to_i
        s = sessions[activity.id].to_i
        p = present[activity.id].to_i
        # La présence se divise par les seules séances ÉVALUABLES — passées, ou déjà
        # pointées (cf. evaluated_sessions_by_activity). Jamais par les séances à venir.
        expected = i * evaluated[activity.id].to_i
        span = seances[activity.id] || {}
        {
          activity: activity,
          # Michael, 2026-10-21 — « Pas de date » partout alors que les séances
          # étaient datées : seules les dates DÉCLARÉES sur l'activité étaient lues,
          # et les sessions reprises de l'ancienne app n'en ont pas. Elles priment
          # toujours ; à défaut, la première et la dernière séance font la période.
          starts_on: activity.starts_on || span[:starts_on],
          ends_on: activity.starts_on ? activity.ends_on : span[:ends_on],
          location: activity.training_location&.name.presence || span[:location],
          cancelled: activity.academy_cancelled?,
          inscrits: i,
          awaiting_deposit: counts.awaiting,
          quota: q,
          fill_rate: (q.positive? ? i.to_f / q : nil),
          sessions: s,
          present: p,
          expected: expected,
          attendance_rate: (expected.positive? ? p.to_f / expected : nil)
        }
      end

      # Totaux hub — agrégats globaux (pondérés) sur les lignes calculées.
      @totals = aggregate(@rows)
      @totals[:attendance_rate] = attendance_rate(@rows)

      # Grouped by activity TYPE, then by DATE (Michael, 2026-10-12): the question
      # « est-ce que ça se remplit ? » is asked type by type (Focus, taille, greffe…),
      # and inside a type the activities follow the calendar. Types in alphabetical
      # order, activities without a type last; undated activities close their group.
      by_date = ->(r) { [ r[:starts_on] || Date.new(9999), r[:activity].name ] }
      @groups = @rows.group_by { |r| r[:activity].training_type }
                     .sort_by { |type, _| [ type ? 0 : 1, type&.name.to_s.downcase ] }
                     .map do |type, rows|
                       { type: type, rows: rows.sort_by(&by_date), totals: aggregate(rows) }
                     end
    end

    private

    # Pondered aggregates over a set of rows — the hub head and each type group share
    # the same arithmetic (Σ inscrits / Σ places, never a mean of per-activity rates).
    def aggregate(rows)
      inscrits = rows.sum { |r| r[:inscrits] }
      quota    = rows.sum { |r| r[:quota] }
      {
        activities: rows.size,
        inscrits: inscrits,
        awaiting_deposit: rows.sum { |r| r[:awaiting_deposit] },
        quota: quota,
        fill_rate: (quota.positive? ? inscrits.to_f / quota : nil)
      }
    end

    # présence moyenne = Σ présences / Σ (inscrits × séances évaluables).
    def attendance_rate(rows)
      expected = rows.sum { |r| r[:expected] }
      expected.positive? ? rows.sum { |r| r[:present] }.to_f / expected : nil
    end

    # Le « Volet financier » (recettes attendues, recettes par pack, ses trois KPI propres)
    # a été DÉMANTELÉ le 2026-07-14 : c'était un troisième tableau financier, en plus du
    # Bilan, sur les mêmes activités. Sa dernière colonne, l'attendu, est partie dans
    # Argent le 2026-10-17 (refonte, étape 6).

    # Les projets `kind: academy`, actifs et non-template, du hub courant (ISC-204).
    def hub_academy_projects
      # #893 — `hors_demo` : le REPORTING exclut les activités de démonstration.
      # Le catalogue (`Academio::ActivitiesController`) les garde, lui, et c'est
      # la ligne de partage : une démo doit se VOIR, elle ne doit pas se COMPTER.
      # Sans ça, une activité fictive entre dans le remplissage moyen, le taux de
      # présence et les places du hub.
      accessible_projects.active.hors_demo.where(kind: "academy", is_template: false)
    end

    # { activity_id => Σ quota } — les catégories sans quota comptent pour 0.
    def quota_by_activity(ids)
      return {} if ids.empty?
      Recording.active
               .where(recordable_type: "ParticipantCategory", bucket_id: ids)
               .joins("JOIN participant_categories pc ON pc.id = recordings.recordable_id")
               .group("recordings.bucket_id")
               .sum(Arel.sql("COALESCE(pc.quota, 0)"))
    end

    # { activity_id => nb sessions datées } — cohérent avec la matrice de présences.
    def sessions_by_activity(ids)
      return {} if ids.empty?
      Recording.active
               .where(recordable_type: "ScheduleEntry", bucket_id: ids)
               .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
               .where.not(se: { starts_at: nil })
               .group("recordings.bucket_id")
               .count
    end

    # { activity_id => { starts_on:, ends_on:, location: } } — la période couverte par
    # les séances datées et non annulées, et le premier lieu saisi sur l'une d'elles.
    # Les dates se lisent dans le fuseau du hub (Time.zone), jamais en UTC : une
    # séance du soir ne doit pas glisser au lendemain.
    def seance_span_by_activity(ids)
      return {} if ids.empty?
      Recording.active.without_cancelled_events
               .where(recordable_type: "ScheduleEntry", bucket_id: ids)
               .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
               .where.not(se: { starts_at: nil })
               .order("se.starts_at")
               .pluck("recordings.bucket_id", "se.starts_at", "se.ends_at", "se.location")
               .group_by(&:first)
               .transform_values do |entries|
                 {
                   starts_on: entries.first[1].in_time_zone.to_date,
                   ends_on: entries.map { |_, s, e, _| (e || s).in_time_zone.to_date }.max,
                   location: entries.map(&:last).find(&:present?)
                 }
               end
    end

    # { activity_id => nb sessions ÉVALUABLES } — le seul dénominateur légitime de la présence.
    #
    # Avant, la présence se divisait par TOUTES les sessions, futures comprises : une activité
    # dont aucune séance n'a encore eu lieu affichait « PRÉSENCE 0 % » en très gros. Ce n'était
    # pas une mesure, c'était un artefact de division — faux, et démoralisant.
    #
    # Une séance est évaluable si elle est PASSÉE (le pointage se fait après coup) OU si des
    # présences y ont déjà été saisies (on ne jette pas une donnée que l'humain a posée, même
    # en avance). Aucune séance évaluable ⇒ la présence n'existe pas ⇒ « — », pas « 0 % ».
    def evaluated_sessions_by_activity(ids)
      return {} if ids.empty?
      Recording.active
               .where(recordable_type: "ScheduleEntry", bucket_id: ids)
               .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
               .joins("LEFT JOIN attendances att ON att.schedule_entry_id = se.id")
               .where("COALESCE(se.ends_at, se.starts_at) < ? OR att.id IS NOT NULL", Time.current)
               .group("recordings.bucket_id")
               .distinct
               .count("recordings.id")
    end

    # { activity_id => nb présences } — présences (present=true) reliant un participant
    # INSCRIT à une session datée de LA MÊME activité (pr.bucket_id = sr.bucket_id).
    # Numérateur et dénominateur partagent donc exactement les mêmes contraintes.
    def present_by_activity(ids)
      return {} if ids.empty?
      Attendance
        .where(present: true)
        .joins("JOIN recordings pr ON pr.recordable_type = 'Participant' AND pr.recordable_id = attendances.participant_id AND pr.status = 'active'")
        .joins("JOIN recordings sr ON sr.recordable_type = 'ScheduleEntry' AND sr.recordable_id = attendances.schedule_entry_id AND sr.status = 'active'")
        .joins("JOIN participants p ON p.id = attendances.participant_id")
        .joins("JOIN schedule_entries se ON se.id = attendances.schedule_entry_id")
        .where("pr.bucket_id = sr.bucket_id")
        .where(pr: { bucket_id: ids })
        .where(p: { status: ENROLLED_STATUSES })
        .where.not(se: { starts_at: nil })
        .group("pr.bucket_id")
        .count
    end
  end
end
