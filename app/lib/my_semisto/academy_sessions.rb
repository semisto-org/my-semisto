module MySemisto
  # Sessions d'une activité Academy pour le portail. Une « session » est un
  # `ScheduleEntry` composé dans le bucket du projet (même modèle que le calendrier
  # projet / Academio, ISC-242) — jamais un modèle parallèle. Le « topic » de la
  # session est le titre de son Recording ; les dates et la logistique vivent sur le
  # ScheduleEntry (starts_at/ends_at, meeting_point, meals_info, accommodation_info,
  # packing_list, location).
  module AcademySessions
    module_function

    # Les recordings ScheduleEntry actifs d'une activité, du plus tôt au plus tard
    # (sessions sans date en fin). On précharge le recordable (et ses champs riches).
    def for(project)
      Recording.active
               .where(recordable_type: "ScheduleEntry", bucket_id: project.id)
               .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
               .order(Arel.sql("se.starts_at ASC NULLS LAST"))
               .preload(:recordable)
               .to_a
    end

    # Les mêmes, pour plusieurs activités en une requête (l'Espace formateur).
    def for_many(project_ids)
      return [] if project_ids.blank?

      Recording.active
               .where(recordable_type: "ScheduleEntry", bucket_id: project_ids)
               .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
               .order(Arel.sql("se.starts_at ASC NULLS LAST"))
               .preload(:recordable)
               .to_a
    end

    # Nombre de sessions datées par activité (une seule requête groupée) — pour la
    # liste Academy (« {n} session(s) »).
    def counts_for(project_ids)
      return {} if project_ids.blank?

      Recording.active
               .where(recordable_type: "ScheduleEntry", bucket_id: project_ids)
               .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
               .where("se.starts_at IS NOT NULL")
               .group(:bucket_id)
               .count
    end
  end
end
